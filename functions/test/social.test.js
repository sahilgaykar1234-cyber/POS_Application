const test = require('node:test');
const assert = require('node:assert');
const s = require('../src/social');

/** Fake fetch: answers by "METHOD path" and records every call. */
function fakeFetch(routes) {
  const calls = [];
  const fn = async (url, init) => {
    const u = new URL(url);
    const path = u.pathname.replace(/^\/v[\d.]+\//, '');
    const params = init.method === 'GET' ? Object.fromEntries(u.searchParams) : Object.fromEntries(new URLSearchParams(init.body));
    calls.push({ method: init.method, path, params });
    const r = routes[`${init.method} ${path}`];
    const body = typeof r === 'function' ? r(params, calls) : r;
    if (body === undefined) return { ok: false, status: 404, json: async () => ({ error: { message: `no route ${path}` } }) };
    return { ok: !body.error, status: body.error ? 400 : 200, json: async () => body };
  };
  fn.calls = calls;
  return fn;
}

test('code exchange: short token → long-lived token', async () => {
  const f = fakeFetch({
    'GET oauth/access_token': (p) => (p.code ? { access_token: 'short' } : { access_token: `long-from-${p.fb_exchange_token}` }),
  });
  const t = await s.exchangeCode({ fetchFn: f, version: 'v23.0', appId: 'A', appSecret: 'S', code: 'C', redirectUri: 'https://x.web.app/meta-callback.html' });
  assert.strictEqual(t, 'long-from-short');
  assert.strictEqual(f.calls[0].params.client_secret, 'S');
  assert.strictEqual(f.calls[0].params.redirect_uri, 'https://x.web.app/meta-callback.html');
});

test('pages with their Instagram accounts', async () => {
  const f = fakeFetch({
    'GET me/accounts': {
      data: [
        { id: '1', name: 'Flamy Wood', access_token: 'pt1', instagram_business_account: { id: 'ig1', username: 'flamywood' } },
        { id: '2', name: 'Other', access_token: 'pt2' },
      ],
    },
  });
  const pages = await s.listPages({ fetchFn: f, version: 'v23.0', userToken: 'u' });
  assert.deepStrictEqual(pages[0], { id: '1', name: 'Flamy Wood', token: 'pt1', igId: 'ig1', igUsername: 'flamywood' });
  assert.strictEqual(pages[1].igId, '');
});

test('status never contains a token', () => {
  const doc = { pages: [{ id: '1', name: 'Flamy Wood', token: 'SECRET', igId: 'ig1', igUsername: 'flamywood' }], selectedPageId: '1' };
  const st = s.publicStatus(doc);
  assert.deepStrictEqual(st, { connected: true, pageName: 'Flamy Wood', instagram: 'flamywood', pages: [] });
  assert.ok(!JSON.stringify(s.publicStatus({ ...doc, selectedPageId: null })).includes('SECRET'));
  assert.strictEqual(s.publicStatus({ ...doc, selectedPageId: null }).pages.length, 1);
  assert.strictEqual(s.publicStatus(null).connected, false);
});

test('connect input: https callback page only', () => {
  assert.ok(s.validateConnectInput({ code: 'c', redirectUri: 'https://suratpos.web.app/meta-callback.html' }).ok);
  assert.ok(s.validateConnectInput({ code: 'c', redirectUri: 'http://localhost:5000/meta-callback.html' }).ok);
  assert.ok(!s.validateConnectInput({ code: 'c', redirectUri: 'http://evil.com/meta-callback.html' }).ok);
  assert.ok(!s.validateConnectInput({ code: 'c', redirectUri: 'https://x.com/other' }).ok);
  assert.ok(!s.validateConnectInput({ redirectUri: 'https://x.com/meta-callback.html' }).ok);
});

test('publish input: formats, size, targets', () => {
  const b64 = Buffer.from('hello').toString('base64');
  const ok = s.validatePublishInput({ media: b64, mimeType: 'image/jpeg', caption: 'hi', targets: ['facebook', 'instagram', 'x'] });
  assert.ok(ok.ok);
  assert.deepStrictEqual(ok.value.targets, ['facebook', 'instagram']);
  assert.strictEqual(ok.value.ext, 'jpg');

  const png = s.validatePublishInput({ media: b64, mimeType: 'image/png', targets: ['facebook', 'instagram'] });
  assert.deepStrictEqual(png.value.targets, ['facebook']);
  assert.ok(png.value.skipped.instagram);

  const webm = s.validatePublishInput({ media: b64, mimeType: 'video/webm', targets: ['instagram'] });
  assert.deepStrictEqual(webm.value.targets, []);
  assert.strictEqual(webm.value.isVideo, true);

  assert.ok(!s.validatePublishInput({ media: b64, mimeType: 'application/pdf', targets: ['facebook'] }).ok);
  assert.ok(!s.validatePublishInput({ media: b64, mimeType: 'image/jpeg', targets: [] }).ok);
  const big = Buffer.alloc(s.MAX_MEDIA_BYTES + 10).toString('base64');
  assert.ok(!s.validatePublishInput({ media: big, mimeType: 'image/jpeg', targets: ['facebook'] }).ok);
  assert.strictEqual(s.validatePublishInput({ media: b64, mimeType: 'image/jpeg', caption: 'x'.repeat(5000), targets: ['facebook'] }).value.caption.length, 2200);
});

test('daily post limit', () => {
  assert.deepStrictEqual(s.nextDailyCount(null, '2026-12-01'), { allowed: true, value: { day: '2026-12-01', count: 1 } });
  assert.strictEqual(s.nextDailyCount({ posts: { day: '2026-12-01', count: s.MAX_POSTS_PER_DAY } }, '2026-12-01').allowed, false);
  assert.strictEqual(s.nextDailyCount({ posts: { day: '2026-11-30', count: 99 } }, '2026-12-01').allowed, true);
});

const page = { id: 'P', token: 'pt', igId: 'IG' };

test('Facebook: photo by URL, video by file_url', async () => {
  const f = fakeFetch({ 'POST P/photos': { id: 'ph', post_id: 'P_1' }, 'POST P/videos': { id: 'v1' } });
  assert.strictEqual(await s.publishToFacebook({ fetchFn: f, version: 'v23.0', page, url: 'https://u', isVideo: false, caption: 'c' }), 'P_1');
  assert.deepStrictEqual(f.calls[0].params, { url: 'https://u', caption: 'c', access_token: 'pt' });
  assert.strictEqual(await s.publishToFacebook({ fetchFn: f, version: 'v23.0', page, url: 'https://u', isVideo: true, caption: 'c' }), 'v1');
  assert.strictEqual(f.calls[1].params.file_url, 'https://u');
});

test('Instagram reel: container, wait until processed, publish', async () => {
  let polls = 0;
  const f = fakeFetch({
    'POST IG/media': { id: 'C1' },
    'GET C1': () => ({ status_code: ++polls < 3 ? 'IN_PROGRESS' : 'FINISHED' }),
    'POST IG/media_publish': { id: 'M1' },
  });
  const slept = [];
  const id = await s.publishToInstagram({ fetchFn: f, version: 'v23.0', page, url: 'https://u', isVideo: true, caption: 'c', sleep: async (ms) => slept.push(ms) });
  assert.strictEqual(id, 'M1');
  assert.strictEqual(f.calls[0].params.media_type, 'REELS');
  assert.strictEqual(slept.length, 2);
  assert.strictEqual(f.calls.at(-1).params.creation_id, 'C1');
});

test('Instagram errors are reported', async () => {
  await assert.rejects(
    s.publishToInstagram({ fetchFn: fakeFetch({}), version: 'v23.0', page: { ...page, igId: '' }, url: 'u', isVideo: false, caption: '', sleep: async () => {} }),
    /No Instagram/,
  );
  const f = fakeFetch({ 'POST IG/media': { id: 'C' }, 'GET C': { status_code: 'ERROR' } });
  await assert.rejects(s.publishToInstagram({ fetchFn: f, version: 'v23.0', page, url: 'u', isVideo: false, caption: '', sleep: async () => {} }), /could not process/);
  const expired = fakeFetch({ 'POST IG/media': { error: { message: 'Session expired', code: 190 } } });
  await assert.rejects(s.publishToInstagram({ fetchFn: expired, version: 'v23.0', page, url: 'u', isVideo: false, caption: '', sleep: async () => {} }), (e) => e.code === 190);
});

test('temporary file URL', () => {
  assert.strictEqual(
    s.tempFileUrl('b.firebasestorage.app', 'tmp-posts/c1/x.jpg', 'T'),
    'https://firebasestorage.googleapis.com/v0/b/b.firebasestorage.app/o/tmp-posts%2Fc1%2Fx.jpg?alt=media&token=T',
  );
});
