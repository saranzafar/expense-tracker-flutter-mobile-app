/* Clip timelines for the cat. Each clip is an optional intro (plays once, reversed to leave) followed by a loop.
 * Hubs: 'stand' and 'sit' are the two rest poses; clips declare where they start and end so the Flutter
 * player can chain them (sit's intro is stand->sit, reversed it is sit->stand). All clips face right
 * (yaw R0, a 3/4 view); Flutter mirrors for left. */
(function (g) {
const { pose, mix, ease, easeOut, clamp, lerp } = g.CatRig;
const R0 = -0.4, P_YAW = -0.22;
const stand = pose('stand'), sit = pose('sit', { eye: 0.9 }), lieSleep = pose('lie'), lie = pose('lie', { neck: 0.12, head: 0.2, fu: 1.4, fl: 1.45, fp: 1.3, hu: 1.5, hl: -1.5, hp: -0.4, tailBase: -0.15, tailCurl: 0.5, tailYaw: 2.8, squash: 0.88 }), sleep = pose('sleep'), groom = pose('groom', { tongue: 1 }),
  lick = pose('lick'), stretch = pose('stretch'), startled = pose('startled');
const N = (n, f) => Array.from({ length: n }, (_, i) => f(i, n));
const E = (o) => Object.assign({ yaw: R0 }, o);
const PPT = 1.43;                                   // seconds swept by one ping-pong half-cycle (one breath)

const CLIPS = {
  walk: () => ({
    hub: ['stand', 'stand'], introFps: 24, loopFps: 24, loopMode: 'loop',
    intro: N(8, (i) => ({ p: stand, e: E({ yaw: P_YAW, walk: ease(i / 8), phase: 2 * Math.PI * i / 24 }), t: i / 24, q: 0 })),
    loop: N(24, (i) => ({ p: stand, e: E({ yaw: P_YAW, walk: 1, phase: 2 * Math.PI * (i + 8) / 24 }), t: (i + 8) / 24, q: 1 }))
  }),
  sit: () => ({
    hub: ['stand', 'sit'], introFps: 24, loopFps: 8, loopMode: 'pingpong',
    intro: N(12, (i) => { const k = ease(i / 11); return { p: mix(stand, sit, k), e: E({ yaw: lerp(P_YAW, R0, k) }), t: i / 24, q: 0 }; }),
    loop: N(12, (i) => ({ p: sit, e: E({ breathe: 1.6 }), t: i / 11 * PPT, q: 0 }))
  }),
  lie: () => ({
    hub: ['sit', 'sit'], introFps: 24, loopFps: 8, loopMode: 'pingpong',
    intro: N(20, (i) => { const k = ease(i / 19); return { p: mix(sit, lie, k), e: E({}), t: i / 24, q: 0 }; }),
    loop: N(12, (i) => ({ p: lie, e: E({ breathe: 1.8 }), t: i / 11 * PPT, q: 0 }))
  }),
  sleep: () => ({
    hub: ['sit', 'sit'], introFps: 24, loopFps: 6, loopMode: 'pingpong',
    intro: N(24, (i) => { const u = i / 23; const k1 = ease(u / 0.55), k2 = ease((u - 0.45) / 0.55); return { p: mix(mix(sit, lieSleep, k1), sleep, k2), e: E({}), t: i / 24, q: 0 }; }),
    loop: N(12, (i) => ({ p: sleep, e: E({ breathe: 2.2 }), t: i / 11 * PPT, q: 0 }))
  }),
  groom: () => ({
    hub: ['sit', 'sit'], introFps: 24, loopFps: 24, loopMode: 'loop',
    intro: N(10, (i) => { const k = ease(i / 9); return { p: mix(sit, groom, k), e: E({ groom: k }), t: i / 24, q: 0 }; }),
    loop: N(24, (i) => ({ p: groom, e: E({ groom: 1 }), t: i / 24, q: 1 }))
  }),
  lick: () => ({
    hub: ['sit', 'sit'], introFps: 24, loopFps: 24, loopMode: 'loop',
    intro: N(12, (i) => { const k = ease(i / 11); return { p: mix(sit, lick, k), e: E({ lick: k }), t: i / 24, q: 0 }; }),
    loop: N(24, (i) => ({ p: lick, e: E({ lick: 1 }), t: i / 24, q: 1 }))
  }),
  stretch: () => ({
    hub: ['stand', 'stand'], introFps: 24, loopFps: 24, loopMode: 'none',
    intro: N(48, (i, n) => { const u = i / (n - 1); const k = u < 0.28 ? ease(u / 0.28) : u > 0.72 ? 1 - ease((u - 0.72) / 0.28) : 1; const trem = u > 0.28 && u < 0.72 ? Math.sin(u * 60) * 0.012 : 0; return { p: mix(stand, stretch, k), e: E({ yaw: P_YAW, jump: 0, nod: trem }), t: i / 24, q: 0 }; }),
    loop: []
  }),
  tail_flick: () => ({
    hub: ['sit', 'sit'], introFps: 24, loopFps: 24, loopMode: 'none',
    intro: N(36, (i, n) => { const u = i / (n - 1); const env = Math.sin(Math.PI * clamp(u * 1.05, 0, 1)); return { p: sit, e: E({ flick: env * 1.3, lash: env * 0.4, earTwitch: env, breathe: 1.2 }), t: i / 24, q: 0 }; }),
    loop: []
  }),
  startled: () => ({
    hub: ['sit', 'sit'], introFps: 24, loopFps: 24, loopMode: 'none',
    intro: N(28, (i, n) => { const u = i / (n - 1); const kin = easeOut(u / 0.14), kout = ease((u - 0.55) / 0.45); const k = u < 0.14 ? kin : 1 - kout; const jump = u < 0.3 ? 0.13 * Math.sin(Math.PI * clamp(u / 0.3, 0, 1)) : 0; return { p: mix(sit, startled, k), e: E({ jump, lash: k * 0.6, flick: k * 0.4 }), t: i / 24, q: 0 }; }),
    loop: []
  }),
  turn: () => ({
    hub: ['stand', 'stand'], introFps: 24, loopFps: 24, loopMode: 'none',
    intro: N(20, (i, n) => { const u = i / (n - 1); const k = ease(u); return { p: stand, e: { yaw: lerp(P_YAW, -Math.PI - P_YAW, k), walk: 0.55 * Math.sin(Math.PI * u), phase: u * Math.PI * 1.2, hyaw: Math.sin(Math.PI * u) * -0.3 }, t: i / 24, q: 0 }; }),
    loop: []
  }),
  turn_away: () => ({
    hub: ['sit', 'sit'], introFps: 24, loopFps: 8, loopMode: 'pingpong',
    intro: N(16, (i) => { const k = ease(i / 15); return { p: mix(sit, pose('sit', { earZ: 0.8, earX: 0.35, eye: 0.6, tailBase: -0.15 }), k), e: E({ yaw: lerp(R0, 1.5, k) }), t: i / 24, q: 0 }; }),
    loop: N(12, (i) => ({ p: pose('sit', { earZ: 0.8, earX: 0.35, eye: 0.6, tailBase: -0.15 }), e: E({ yaw: 1.5, lash: 0.5 + 0.5 * Math.sin(i / 11 * Math.PI), breathe: 1.4 }), t: i / 11 * PPT, q: 0 }))
  })
};
g.CatClips = { CLIPS, order: Object.keys(CLIPS) };
})(window);
