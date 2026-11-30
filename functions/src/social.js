/**
 * One-tap posting to a cafe's Facebook Page and Instagram business account
 * (Grow › Today). Pure helpers + Graph API calls with an injected fetch, so
 * they are unit-tested without the network.
 *
 * Storage footprint: one private Firestore doc per cafe
 * (cafes/{cafeId}/private/social) holding the Page token, and a temporary
 * file per post (tmp-posts/…) that is deleted as soon as Meta fetched it.
 */

const MAX_MEDIA_BYTES = 7 * 1024 * 1024;
const MAX_CAPTION = 2200; // Instagram's limit
const MAX_POSTS_PER_DAY = 15;
const MIME_EXT = { 'image/jpeg': 'jpg', 'image/png': 'png', 'video/mp4': 'mp4', 'video/webm': 'webm' };

class GraphError extends Error {
  constructor(message, code) {
    super(message);
    this.code = code;
  }
}

/** Calls the Graph API. GET params go in the URL, POST params in the body. */
async function graph(fetchFn, version, method, path, params = {}) {
  const url = new URL(`https://graph.facebook.com/${version}/${path}`);
  let res;
  if (method === 'GET') {
    for (const [k, v] of Object.entries(params)) url.searchParams.set(k, String(v));
    res = await fetchFn(url.toString(), { method: 'GET' });
  } else {
    res = await fetchFn(url.toString(), {
      method,
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams(Object.entries(params).map(([k, v]) => [k, String(v)])).toString(),
    });
  }
  let json = {};
  try {
    json = await res.json();
  } catch (_) {
    json = {};
  }
  if (!res.ok || (json && json.error)) {
    const e = (json && json.error) || {};
    throw new GraphError(e.error_user_msg || e.message || `Facebook answered ${res.status}`, e.code);
  }
  return json;
}

/** OAuth code → long-lived user token (about 60 days). */
async function exchangeCode({ fetchFn, version, appId, appSecret, code, redirectUri }) {
  const short = await graph(fetchFn, version, 'GET', 'oauth/access_token', {
    client_id: appId,
    client_secret: appSecret,
    redirect_uri: redirectUri,
    code,
  });
  const long = await graph(fetchFn, version, 'GET', 'oauth/access_token', {
    grant_type: 'fb_exchange_token',
    client_id: appId,
    client_secret: appSecret,
    fb_exchange_token: short.access_token,
  });
  return long.access_token;
}

/**
 * The Pages the person manages, each with its Page token (does not expire
 * when taken from a long-lived user token) and linked Instagram account.
 */
async function listPages({ fetchFn, version, userToken }) {
  const r = await graph(fetchFn, version, 'GET', 'me/accounts', {
    fields: 'id,name,access_token,instagram_business_account{id,username}',
    limit: 50,
    access_token: userToken,
  });
  return (r.data || []).map((p) => ({
    id: String(p.id),
    name: String(p.name || ''),
    token: String(p.access_token || ''),
    igId: p.instagram_business_account ? String(p.instagram_business_account.id) : '',
    igUsername: p.instagram_business_account ? String(p.instagram_business_account.username || '') : '',
  }));
}

function selectedPage(doc) {
  if (!doc || !Array.isArray(doc.pages)) return null;
  return doc.pages.find((p) => p.id === doc.selectedPageId) || null;
}

/** What the app may see: never a token. */
function publicStatus(doc) {
  const page = selectedPage(doc);
  if (page) return { connected: true, pageName: page.name, instagram: page.igUsername || '', pages: [] };
  const pages = doc && Array.isArray(doc.pages) ? doc.pages.map((p) => ({ id: p.id, name: p.name, instagram: p.igUsername || '' })) : [];
  return { connected: false, pageName: '', instagram: '', pages };
}

function validateConnectInput(data) {
  const code = data && typeof data.code === 'string' ? data.code.trim() : '';
  const redirectUri = data && typeof data.redirectUri === 'string' ? data.redirectUri.trim() : '';
  if (!code || code.length > 2000) return { ok: false, error: 'Missing Facebook login code.' };
  let u;
  try {
    u = new URL(redirectUri);
  } catch (_) {
    return { ok: false, error: 'Invalid return address.' };
  }
  const local = u.hostname === 'localhost' || u.hostname === '127.0.0.1';
  if ((u.protocol !== 'https:' && !local) || !u.pathname.endsWith('/meta-callback.html')) {
    return { ok: false, error: 'Invalid return address.' };
  }
  return { ok: true, value: { code, redirectUri } };
}

/**
 * Checks a publish request. Instagram is dropped for formats it does not
 * take (PNG photos, WebM videos) and reported as an error for it.
 */
function validatePublishInput(data) {
  if (!data || typeof data !== 'object') return { ok: false, error: 'Nothing to post.' };
  const mimeType = String(data.mimeType || '');
  if (!MIME_EXT[mimeType]) return { ok: false, error: 'Only JPEG/PNG images and MP4/WebM videos can be posted.' };
  if (typeof data.media !== 'string' || data.media.length === 0) return { ok: false, error: 'Nothing to post.' };
  if (data.media.length > Math.ceil((MAX_MEDIA_BYTES * 4) / 3) + 4) return { ok: false, error: 'The file is too big (max 7 MB).' };
  const buffer = Buffer.from(data.media, 'base64');
  if (buffer.length === 0 || buffer.length > MAX_MEDIA_BYTES) return { ok: false, error: 'The file is too big (max 7 MB).' };
  const caption = typeof data.caption === 'string' ? data.caption.slice(0, MAX_CAPTION) : '';
  const wanted = Array.isArray(data.targets) ? [...new Set(data.targets.filter((t) => t === 'facebook' || t === 'instagram'))] : [];
  if (wanted.length === 0) return { ok: false, error: 'Choose where to post.' };
  const igOk = mimeType === 'image/jpeg' || mimeType === 'video/mp4';
  const targets = wanted.filter((t) => t !== 'instagram' || igOk);
  const skipped = {};
  if (wanted.includes('instagram') && !igOk) skipped.instagram = 'Instagram needs a JPEG photo or an MP4 video.';
  return { ok: true, value: { buffer, mimeType, caption, targets, skipped, isVideo: mimeType.startsWith('video/'), ext: MIME_EXT[mimeType] } };
}

/** Posts-per-day counter (protects the free quota and the Page). */
function nextDailyCount(doc, dayKey) {
  const p = (doc && doc.posts) || {};
  const count = p.day === dayKey ? Number(p.count) || 0 : 0;
  return { allowed: count < MAX_POSTS_PER_DAY, value: { day: dayKey, count: count + 1 } };
}

async function publishToFacebook({ fetchFn, version, page, url, isVideo, caption }) {
  const r = isVideo
    ? await graph(fetchFn, version, 'POST', `${page.id}/videos`, { file_url: url, description: caption, access_token: page.token })
    : await graph(fetchFn, version, 'POST', `${page.id}/photos`, { url, caption, access_token: page.token });
  return r.post_id || r.id;
}

async function publishToInstagram({ fetchFn, version, page, url, isVideo, caption, sleep, maxWaitMs = 150000 }) {
  if (!page.igId) throw new GraphError('No Instagram business account is linked to this Facebook Page.');
  const params = isVideo
    ? { media_type: 'REELS', video_url: url, caption, share_to_feed: 'true', access_token: page.token }
    : { image_url: url, caption, access_token: page.token };
  const container = await graph(fetchFn, version, 'POST', `${page.igId}/media`, params);
  // Instagram fetches and processes the file first (videos take a while).
  const started = Date.now();
  for (;;) {
    const s = await graph(fetchFn, version, 'GET', container.id, { fields: 'status_code', access_token: page.token });
    if (!s.status_code || s.status_code === 'FINISHED') break;
    if (s.status_code === 'ERROR' || s.status_code === 'EXPIRED') throw new GraphError('Instagram could not process the file.');
    if (Date.now() - started > maxWaitMs) throw new GraphError('Instagram is taking too long. Please try again.');
    await sleep(3000);
  }
  const r = await graph(fetchFn, version, 'POST', `${page.igId}/media_publish`, { creation_id: container.id, access_token: page.token });
  return r.id;
}

/** Download URL of a Storage file with a token (Meta fetches it once). */
function tempFileUrl(bucketName, path, token) {
  return `https://firebasestorage.googleapis.com/v0/b/${bucketName}/o/${encodeURIComponent(path)}?alt=media&token=${token}`;
}

module.exports = {
  GraphError,
  MAX_MEDIA_BYTES,
  MAX_POSTS_PER_DAY,
  graph,
  exchangeCode,
  listPages,
  selectedPage,
  publicStatus,
  validateConnectInput,
  validatePublishInput,
  nextDailyCount,
  publishToFacebook,
  publishToInstagram,
  tempFileUrl,
};
