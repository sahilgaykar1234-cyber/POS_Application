import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

web.AudioContext? _ctx;

/// Loud counter "order ready" bell: the familiar two-tone ding-dong, played
/// twice like the chime at McDonald's / Burger King. Made with Web Audio.
void playOrderChime() {
  try {
    final ctx = _ctx ??= web.AudioContext();
    if (ctx.state == 'suspended') ctx.resume();
    final t = ctx.currentTime;

    // Master chain: gain -> compressor -> speakers, so the bell is loud
    // without clipping.
    final master = ctx.createGain();
    master.gain.value = 1.0;
    final comp = ctx.createDynamicsCompressor();
    comp.threshold.value = -3;
    comp.knee.value = 6;
    comp.ratio.value = 3;
    comp.attack.value = 0.002;
    comp.release.value = 0.2;
    master.connect(comp);
    comp.connect(ctx.destination);

    // A struck bell: the fundamental plus inharmonic partials, each decaying
    // quickly. This is what makes it ring like a counter bell instead of a
    // flat phone beep.
    void strike(double freq, double start, double decay, double level) {
      const ratios = [1.0, 2.0, 3.0, 4.2, 5.4];
      const amps = [1.0, 0.45, 0.22, 0.12, 0.07];
      for (var i = 0; i < ratios.length; i++) {
        final osc = ctx.createOscillator();
        osc.type = 'sine';
        osc.frequency.value = freq * ratios[i];
        final g = ctx.createGain();
        g.gain.setValueAtTime(0.0001, t + start);
        g.gain.exponentialRampToValueAtTime(level * amps[i], t + start + 0.006);
        g.gain.exponentialRampToValueAtTime(
          0.0001,
          t + start + decay * (1 - i * 0.12),
        );
        osc.connect(g);
        g.connect(master);
        osc.start(t + start);
        osc.stop(t + start + decay + 0.05);
      }
    }

    // "Ding-dong … ding-dong": the old A5 -> E5 two-tone, now a bright bell.
    strike(880, 0.00, 0.55, 0.60);
    strike(660, 0.28, 0.80, 0.65);
    strike(880, 1.10, 0.55, 0.60);
    strike(660, 1.38, 0.80, 0.65);

    Timer(const Duration(milliseconds: 2400), () {
      try {
        master.disconnect();
        comp.disconnect();
      } catch (_) {}
    });
  } catch (_) {
    // Browser blocked audio (no user interaction yet) – the pop-up still shows.
  }
}

bool get systemAlertsSupported {
  try {
    return globalContext.has('Notification');
  } catch (_) {
    return false;
  }
}

String get systemAlertPermission {
  if (!systemAlertsSupported) return 'denied';
  try {
    return web.Notification.permission;
  } catch (_) {
    return 'denied';
  }
}

Future<String> requestSystemAlerts() async {
  if (!systemAlertsSupported) return 'denied';
  try {
    final r = await web.Notification.requestPermission().toDart;
    return r.toDart;
  } catch (_) {
    return systemAlertPermission;
  }
}

void showSystemAlert(String title, String body, {String? tag}) {
  if (systemAlertPermission != 'granted') return;
  try {
    if (!web.document.hidden) return; // the in-app pop-up is enough
    final n = web.Notification(title, web.NotificationOptions(body: body, icon: 'favicon.png', tag: tag ?? ''));
    n.onclick = ((web.Event _) {
      web.window.focus();
      n.close();
    }).toJS;
  } catch (_) {}
}
