/* dscore.c : DraconSynth's native DSP core (loaded by gamedata/native.lua through LuaJIT's FFI).
 *
 * The Lua engine (engine.lua) keeps the sequencer, note setup and every decision; this file does the per-sample
 * work: voices (VA / wavetable / additive / FM / sample oscillators, filters, envelopes, LFOs, modulation matrix),
 * the per-layer effects (afx.lua) and the track mixer + master delay. It is a line-by-line port of the Lua code,
 * so both engines sound the same (tests/run.lua compares them).
 *
 * Freestanding C: no libc, no libm (own sin / exp2 / log2), so one source builds for Linux x86_64, ARM64 (the
 * TrimUI Brick) and Windows x64 with clang alone (native/build.sh). Memory is allocated by Lua (ffi.new).
 * The structs below must match native.lua's ffi.cdef; ds_sizes() lets Lua check that.
 */

typedef unsigned long long u64;
typedef _Bool bool;

#ifdef _WIN32
#define EXPORT __declspec(dllexport)
int _fltused = 0;
#else
#define EXPORT __attribute__((visibility("default")))
#endif

#define DS_VERSION 5
#define MAXN 2048
#define NCH 16

/* ------------------------------------------------------------------ structs (keep in step with native.lua) */

typedef struct {
  int osc;                    /* 1 va, 2 wt, 3 add, 4 fm, 5 sample, 6 gran, 7 morph */
  double a, d, s, r;
  int mdest;                  /* 0 none, 1 wtpos, 2 level, 3 pan, 4 fine, 5 cut, 6 fb */
  double menv;
  double cut, fenv, res, drive, ktrack;
  int ftype, fmodel;          /* 1 lp 2 hp 3 bp 4 notch ; 1 svf 2 svf24 3 ladder 4 ms20 */
  bool fon;
  double fa, fd, fs, fr, pa, pd, ps, pr, penv, ma, md, ms, mr;
  double sweepMs, sweep, detune;
  double wtPos, wtScan, wtScanMs;
  int wtScanMode;             /* 1 once 2 loop 3 pingpong */
  int nf;
  bool additive;
  float *frames[64];
  bool vaOn[7];
  int vaWave[7];              /* 1 square 2 pulse25 3 pulse12 4 saw 5 tri 6 sine 7 noise */
  double vaLevel[7], vaCoarse[7], vaFine[7];
  double opRatio[9], opFine[9], opA[9], opD[9], opS[9], opR[9];
  int opWave[9];              /* 1 sine 2 tri 3 saw 4 square */
  bool fmUsed[9];
  double fmMx[9][9], fmOut[9];
  int lfoWave[7];             /* 1 sine 2 tri 3 saw 4 ramp 5 square 6 sh 7 smooth */
  int lfoMode[7];             /* 1 retrig 2 free 3 once */
  double lfoHz[7], lfoDelay[7], lfoFade[7];
  int fxType[7];              /* Song.AFX_TYPES index - 1: 0 off, 1 drive ... 11 trem */
  double fxMix[7], fxP[7][5];
  float *vaTab[7];            /* wave 8 "draw": DRAW_N points per oscillator (or NULL) */
  /* GRANULAR (osc 6): position/spray %, size ms, density /s, jitter cents, scan %, reverse %, window 1..3 */
  double grPos, grSpray, grSize, grDens, grJit, grScan, grRev;
  int grWin;
  /* MORPH (osc 7): the VA oscillators morphed in order; mode 1 forward 2 backward 3 loop 4 loopback 5 pingpong 6 hold */
  double morphPos, morphMs;
  int morphMode;
} ds_layer;
#define DRAW_N 64

typedef struct {
  /* control values, written by Lua before every render */
  double pitch, tr, arpOff, vibOff, vol, rel, rgain, pan, root, tune;
  /* amp envelope */
  double env, relStep, relLvl;
  int stage;
  /* oscillators */
  double phase, pos;
  bool loopOn;
  double ls, le;
  float *smp;
  double smpLen, smpRate;
  /* filter, pitch, mod envelopes (block rate) */
  double fe, frs, frl, pe, prs, prl, me, mrs, mrl;
  int fst, pst, mst;
  double ic1, ic2, ic3, ic4, lz, sweepT, peak;
  double ph[7], nz[7];
  bool fmInit;
  double fph[9], fo1[9], fo2[9], oe[9], ors[9];
  int ost[9];
  /* modulation matrix */
  int nroutes;
  int rs[257], rd[257];
  double ra[257];
  double dv[38], srcv[14];
  double lph[7], lsh0[7], lsh1[7];
  bool ldone[7], luse[7];
  /* GRANULAR: time to the next grain, scan offset, 16 grains (1-based; gLen 0 = free) */
  double gT, gScan;
  double gPos[17], gInc[17], gAge[17], gLen[17];
} ds_voice;

typedef struct {
  int n;
  double dv[38];
  double md, fet, amp, scan;
} ds_mon;

typedef struct {
  int type, size, w;
  double ph, lpl, lpr, hold, hl, hr, fl, fr, env, gain, key;
  double zl[13], zr[13];
  double eqc[3][5], eqs[3][8];
  int ci[8], cn[8], co[8];
  double clp[8];
  int ai[4], an[4], ao[4];
  int presize, pw;
  float *b1, *b2;
} ds_fx;

typedef struct {
  float bl[MAXN], br[MAXN];
  double dxl, dxr, dyl, dyr;
  ds_fx *st[7];
  int bad;
} ds_unit;

typedef struct {
  float CL[NCH][MAXN], CR[NCH][MAXN];
  float outL[MAXN], outR[MAXN], SL[MAXN], SR[MAXN];
  /* per track, written by Lua before ds_mixdown */
  bool used[NCH];
  double g[NCH], gl[NCH], gr[NCH], send[NCH], cut[NCH], res[NCH];
  /* track filter state */
  double fkey[NCH], fb0[NCH], fb1[NCH], fb2[NCH], fa1[NCH], fa2[NCH];
  double lx1[NCH], lx2[NCH], ly1[NCH], ly2[NCH], rx1[NCH], rx2[NCH], ry1[NCH], ry2[NCH];
  bool ftail[NCH], proc[NCH];
  /* master delay */
  float *DL, *DR;
  int dlen, dw, ddel, sinceSend;
  double dfb, dwet;
  bool delayTail;
  double rate;
} ds_eng;

/* ------------------------------------------------------------------ math without libm */

#define PI 3.14159265358979323846
#define TWO_PI 6.28318530717958647692
#define HALF_PI 1.57079632679489661923
#define LN2 0.69314718055994530942
#define LOG2E 1.44269504088896340736
#define SQRT2 1.41421356237309504880
#define BASE_FREQ 261.6255653

static inline double dmin(double a, double b) { return a < b ? a : b; }
static inline double dmax(double a, double b) { return a > b ? a : b; }
static inline double dabs(double a) { return a < 0 ? -a : a; }

static inline double dfloor(double x) {
  if (x >= 9.0e15 || x <= -9.0e15 || x != x) return x;
  double d = (double)(long long)x;
  return d > x ? d - 1.0 : d;
}

static double dsin(double x) {
  if (x != x) return x;
  x -= dfloor(x * (1.0 / TWO_PI) + 0.5) * TWO_PI;            /* -pi .. pi */
  if (x > HALF_PI) x = PI - x; else if (x < -HALF_PI) x = -PI - x;
  double x2 = x * x;
  return x * (1 + x2 * (-1 / 6. + x2 * (1 / 120. + x2 * (-1 / 5040. + x2 * (1 / 362880. + x2 * (-1 / 39916800.
    + x2 * (1 / 6227020800. + x2 * (-1 / 1307674368000.))))))));
}
static inline double dcos(double x) { return dsin(x + HALF_PI); }
static inline double dtan(double x) { return dsin(x) / dcos(x); }

static double dexp2(double x) {
  if (x != x) return x;
  if (x < -1020) return 0;
  if (x > 1020) x = 1020;
  double fi = dfloor(x);
  double y = (x - fi) * LN2;
  double r = 1 + y * (1 + y * (1 / 2. + y * (1 / 6. + y * (1 / 24. + y * (1 / 120. + y * (1 / 720. + y * (1 / 5040.
    + y * (1 / 40320. + y * (1 / 362880. + y * (1 / 3628800. + y * (1 / 39916800.)))))))))));
  union { double d; u64 u; } b;
  b.u = (u64)((long long)fi + 1023) << 52;
  return r * b.d;
}
static double dlog2(double x) {
  union { double d; u64 u; } b;
  b.d = x;
  int e = (int)((b.u >> 52) & 0x7ff) - 1023;
  b.u = (b.u & 0x000fffffffffffffULL) | 0x3ff0000000000000ULL;
  double m = b.d;
  if (m > SQRT2) { m *= 0.5; e++; }
  double s = (m - 1) / (m + 1), s2 = s * s;
  double ln = 2 * s * (1 + s2 * (1 / 3. + s2 * (1 / 5. + s2 * (1 / 7. + s2 * (1 / 9. + s2 * (1 / 11. + s2 * (1 / 13.
    + s2 * (1 / 15.))))))));
  return e + ln * LOG2E;
}
static inline double dexp(double x) { return dexp2(x * LOG2E); }
static inline double dpow(double a, double b) {
  if (b == 0) return 1;
  if (a <= 0) return 0;
  return dexp2(b * dlog2(a));
}
static inline double dsqrt(double x) { return __builtin_sqrt(x); }

static u64 rng = 0x2545F4914F6CDD1DULL;
static bool rconst = 0;           /* tests: every random number is 0.5 */
static inline double drand(void) {
  if (rconst) return 0.5;
  rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17;
  return (double)(rng >> 11) * (1.0 / 9007199254740992.0);
}

static inline double sat(double x) {
  if (x > 3) return 1; else if (x < -3) return -1;
  double x2 = x * x;
  return x * (27 + x2) / (27 + 9 * x2);
}

static void zero(float *p, int n) { for (int i = 0; i < n; i++) p[i] = 0; }

/* sine lookup (1024 points, linear interpolation) as in engine.lua */
#define SN 1024
static double SINT[SN + 1];
static bool sintReady = 0;
static void initSint(void) {
  if (sintReady) return;
  for (int i = 0; i <= SN; i++) SINT[i] = dsin(TWO_PI * i / SN);
  sintReady = 1;
}
static inline double sinLook(double phase) {
  double x = phase * SN; int i = (int)x; double a = SINT[i];
  return a + (SINT[i + 1] - a) * (x - i);
}

/* ------------------------------------------------------------------ voices */

static inline void envStep(double *e, int *st, double rs, double a, double d, double s, double bm) {
  if (*st == 1) {
    if (a <= 0) { *e = 1; *st = 2; } else { *e += bm / a; if (*e >= 1) { *e = 1; *st = 2; } }
  }
  if (*st == 2) {
    if (d <= 0) { *e = s; *st = 3; } else { *e -= (1 - s) * bm / d; if (*e <= s) { *e = s; *st = 3; } }
  } else if (*st == 4) {
    *e -= rs;
    if (*e <= 0) { *e = 0; *st = 0; }
  }
}

static const double ENV_HI[5] = { 0, 5000, 8000, 100, 8000 };
static double envMod(double base, int j, double d) {
  if (d == 0) return base;
  if (j == 3) return dmin(100, dmax(0, base + d * 100));
  double hi = ENV_HI[j];
  double f = dmin(1, dmax(0, dsqrt(dmax(0, base) / hi) + d));
  return hi * f * f;
}

static double scanProgress(int mode, double x) {
  if (mode == 2) return x - dfloor(x);
  if (mode == 3) { double f = x - dfloor(x / 2) * 2; return f > 1 ? 2 - f : f; }
  return dmin(1, x);
}

/* Song.morphProgress: u (0..1 along the sequence) at x = time / morph time, start = morphPos / 100 */
static double morphProgress(int mode, double start, double x) {
  if (mode == 6) return start;
  if (mode == 1) return dmin(1, start + x);
  if (mode == 2) return 1 - dmin(1, start + x);
  double t = start + x;
  if (mode == 3) return t - dfloor(t);
  if (mode == 4) return 1 - (t - dfloor(t));
  double f = t - dfloor(t / 2) * 2;
  return f > 1 ? 2 - f : f;
}

static double S[16];

/* PolyBLEP: rounds the jump of a saw / pulse over the two samples around it, so high notes do not alias */
static inline double polyBlep(double t, double dt) {
  if (t < dt) { t = t / dt; return t + t - t * t - 1; }
  if (t > 1 - dt) { t = (t - 1) / dt; return t * t + t + t + 1; }
  return 0;
}

static void vaPass(int w, int m, double *phase, double inc, double g, double *noise, bool add, const float *tab) {
  double ph = *phase;
  if (w == 8) {
    for (int k = 0; k < m; k++) {
      ph += inc;
      if (ph >= 1) ph -= dfloor(ph);
      double s = 0;
      if (tab) {
        double x = ph * DRAW_N;
        int i = (int)x;
        if (i >= DRAW_N) i = DRAW_N - 1;
        double a = tab[i];
        s = (a + (tab[(i + 1) % DRAW_N] - a) * (x - i)) * 0.6;
      }
      S[k] = (add ? S[k] : 0) + s * g;
    }
    *phase = ph;
    return;
  }
  if (w == 7) {
    double nz = *noise;
    for (int k = 0; k < m; k++) {
      ph += inc;
      if (ph >= 1) { ph -= dfloor(ph); nz = drand() * 2 - 1; }
      S[k] = (add ? S[k] : 0) + nz * 0.6 * g;
    }
    *phase = ph; *noise = nz;
    return;
  }
  /* saw and pulse: the plain shape, corrected (polyBlep) only in the two samples around a jump. One loop per wave: the
     detuned saws of the pads are the busiest code of the whole engine */
  bool bl = inc > 0 && inc < 0.5;
  double hi = bl ? 1 - inc : 2, lo = bl ? inc : -1;
  if (w == 4) {
    for (int k = 0; k < m; k++) {
      ph += inc;
      if (ph >= 1) ph -= dfloor(ph);
      double s = 2 * ph - 1;
      if (ph < lo || ph > hi) s -= polyBlep(ph, inc);
      S[k] = (add ? S[k] : 0) + s * 0.6 * g;
    }
  } else if (w == 5) {
    for (int k = 0; k < m; k++) {
      ph += inc;
      if (ph >= 1) ph -= dfloor(ph);
      double s = ph < 0.5 ? 4 * ph - 1 : 3 - 4 * ph;
      S[k] = (add ? S[k] : 0) + s * g;
    }
  } else if (w == 6) {
    for (int k = 0; k < m; k++) {
      ph += inc;
      if (ph >= 1) ph -= dfloor(ph);
      S[k] = (add ? S[k] : 0) + sinLook(ph) * g;
    }
  } else {
    double pw = w == 2 ? 0.25 : (w == 3 ? 0.125 : 0.5);
    for (int k = 0; k < m; k++) {
      ph += inc;
      if (ph >= 1) ph -= dfloor(ph);
      double s = ph < pw ? 0.5 : -0.5;
      if (ph < lo || ph > hi) s += 0.5 * polyBlep(ph, inc);
      double q = ph - pw;
      if (q < 0) q += 1;
      if (q < lo || q > hi) s -= 0.5 * polyBlep(q, inc);
      S[k] = (add ? S[k] : 0) + s * g;
    }
  }
  *phase = ph;
}

#define FM_DEPTH 2.5
typedef struct {
  int n, ord[9], nsrc[9], src[9][9];
  double amt[9][9], outA[9], fb0[9], inc[9], fbv[9];
  int wv[9];
} fmnet;

static void fmSetup(const ds_layer *L, fmnet *F) {
  F->n = 0;
  for (int j = 8; j >= 1; j--) {
    if (!L->fmUsed[j]) continue;
    F->ord[++F->n] = j;
    int n = 0;
    for (int i = 1; i <= 8; i++) {
      double a = L->fmMx[i][j];
      if (i != j && a > 0 && L->fmUsed[i]) { n++; F->src[j][n] = i; F->amt[j][n] = a / 100 * FM_DEPTH; }
    }
    F->nsrc[j] = n;
    F->outA[j] = L->fmOut[j] / 100;
    F->fb0[j] = L->fmMx[j][j] / 100;
    F->wv[j] = L->opWave[j];
  }
}

static void fmBlock(ds_voice *v, const ds_layer *L, fmnet *F, double f, double rate, double bm, double fbm, int m) {
  for (int q = 1; q <= F->n; q++) {
    int j = F->ord[q];
    envStep(&v->oe[j], &v->ost[j], v->ors[j], L->opA[j], L->opD[j], L->opS[j] / 100, bm);
    F->inc[j] = f * L->opRatio[j] * dexp2(L->opFine[j] / 1200) / rate;
    double fb = F->fb0[j];
    if (fb > 0 || fbm != 0) fb = dmin(1, dmax(0, fb + fbm));
    F->fbv[j] = fb * 0.3;
  }
  double *ph = v->fph, *o1 = v->fo1, *o2 = v->fo2, *oe = v->oe;
  for (int k = 0; k < m; k++) {
    double sum = 0;
    for (int q = 1; q <= F->n; q++) {
      int j = F->ord[q];
      double p = ph[j] + F->inc[j];
      if (p >= 1) p -= dfloor(p);
      ph[j] = p;
      double x = p;
      int ns = F->nsrc[j];
      for (int t = 1; t <= ns; t++) x += o1[F->src[j][t]] * F->amt[j][t];
      double fb = F->fbv[j];
      if (fb > 0) x += fb * (o1[j] + o2[j]);
      x -= dfloor(x);
      int w = F->wv[j];
      double y;
      if (w == 1) y = sinLook(x);
      else if (w == 2) y = x < 0.5 ? 4 * x - 1 : 3 - 4 * x;
      else if (w == 3) y = 2 * x - 1;
      else y = x < 0.5 ? 0.7 : -0.7;
      y *= oe[j];
      o2[j] = o1[j]; o1[j] = y;
      sum += y * F->outA[j];
    }
    S[k] = sum;
  }
}

static double lfoStep(ds_voice *v, const ds_layer *L, int k, double bm, double rm, double tms) {
  double hz = L->lfoHz[k];
  if (rm != 0) hz *= dexp2(dmax(-1, dmin(1, rm)) * 3);
  double ph = v->lph[k];
  int mode = L->lfoMode[k];
  if (mode == 3 && v->ldone[k]) ph = 0.99999;
  else {
    ph += hz * bm / 1000;
    if (ph >= 1) {
      if (mode == 3) { ph = 0.99999; v->ldone[k] = 1; }
      else { ph -= dfloor(ph); v->lsh0[k] = v->lsh1[k]; v->lsh1[k] = drand() * 2 - 1; }
    }
  }
  v->lph[k] = ph;
  double y;
  switch (L->lfoWave[k]) {
    case 1: y = dsin(ph * TWO_PI); break;
    case 2: y = ph < 0.25 ? 4 * ph : (ph < 0.75 ? 2 - 4 * ph : 4 * ph - 4); break;
    case 3: y = 2 * ph - 1; break;
    case 4: y = 1 - 2 * ph; break;
    case 5: y = ph < 0.5 ? 1 : -1; break;
    case 6: y = v->lsh1[k]; break;
    default: { double a = v->lsh0[k], b = v->lsh1[k]; y = a + (b - a) * (0.5 - 0.5 * dcos(PI * ph)); }
  }
  double d = L->lfoDelay[k], f = L->lfoFade[k];
  if (tms < d) y = 0; else if (f > 0 && tms < d + f) y = y * (tms - d) / f;
  return y;
}

/* render one voice into out[i0 .. i0+n-1]; returns the amp envelope stage (0 = the voice ended) */
/* GRANULAR: engine.lua grainBlock, the same steps in the same order */
#define NGRAIN 16
static void grainBlock(ds_voice *v, const ds_layer *L, const float *data, double len, double srate, double rate,
                       double p, double modPos, double dvPos, int m) {
  double span = len - 1;
  double inc0 = dexp2((p - v->root + v->tune / 100) / 12) * srate / rate;
  double gsz = dmax(32, dfloor(L->grSize * rate / 1000));
  double interval = rate / dmax(1, L->grDens);
  double pos = L->grPos + modPos * 100 + dvPos * 100;
  pos = dmin(100, dmax(0, pos));
  double center = 1 + pos / 100 * span + v->gScan;
  double spray = L->grSpray / 100 * span * 0.5;
  double jit = L->grJit / 1200, rev = L->grRev;
  int win = L->grWin;
  double ov = gsz / interval;
  double norm = 1 / dsqrt(dmax(1, ov));
  double gT = v->gT;
  for (int k = 0; k < m; k++) {
    gT -= 1;
    if (gT <= 0) {
      gT += interval;
      int j = 1;
      while (j <= NGRAIN && v->gLen[j] > 0) j++;
      if (j <= NGRAIN) {
        double st = center + (drand() * 2 - 1) * spray;
        while (st >= len) st -= span;
        while (st < 1) st += span;
        double inc = inc0;
        if (jit > 0) inc = inc * dexp2((drand() * 2 - 1) * jit);
        if (rev > 0 && drand() * 100 < rev) inc = -inc;
        v->gPos[j] = st; v->gInc[j] = inc; v->gAge[j] = 0; v->gLen[j] = gsz;
      }
    }
    double s = 0;
    for (int j = 1; j <= NGRAIN; j++) {
      double gl = v->gLen[j];
      if (gl > 0) {
        double x = v->gAge[j] / gl, w;
        if (win == 1) { w = 4 * x * (1 - x); w = w * w; }
        else if (win == 2) w = 1 - dabs(2 * x - 1);
        else w = dmin(1, 10 * dmin(x, 1 - x));
        double ps = v->gPos[j];
        while (ps >= len) ps -= span;
        while (ps < 1) ps += span;
        double ip = dfloor(ps);
        int ii = (int)ip;
        double a = data[ii];
        s += (a + (data[ii + 1] - a) * (ps - ip)) * w;
        v->gPos[j] = ps + v->gInc[j];
        double ag = v->gAge[j] + 1;
        if (ag >= gl) v->gLen[j] = 0; else v->gAge[j] = ag;
      }
    }
    S[k] = s * norm;
  }
  v->gT = gT;
  double sc = v->gScan + m * L->grScan / 100 * srate / rate;
  if (span > 0) {
    while (sc >= span) sc -= span;
    while (sc <= -span) sc += span;
  }
  v->gScan = sc;
}

EXPORT int ds_render_voice(ds_voice *v, const ds_layer *L, float *outL, float *outR, int i0, int n,
                           double master, ds_mon *mon, double rate) {
  outL += i0; outR += i0;
  int osc = L->osc;
  double att = 1 / dmax(1, L->a * rate / 1000);
  double sus = L->s / 100;
  double dec = (1 - sus) / dmax(1, L->d * rate / 1000);
  double env = v->env, relStep = v->relStep;
  int stage = v->stage;
  double bm = 16000 / rate;
  double baseVol = (v->vol / 64) * v->rgain * v->rel;
  int mdest = L->mdest;
  double menv = L->menv / 100;
  double cut0 = L->cut, fenvAmt = L->fenv, res0 = L->res, drive0 = L->drive, ktrack = L->ktrack / 100;
  int ftype = L->ftype, fmodel = L->fmodel;
  double ic1 = v->ic1, ic2 = v->ic2, ic3 = v->ic3, ic4 = v->ic4, lz = v->lz;
  double fa = L->fa, fd = L->fd, fs = L->fs / 100;
  double pa = L->pa, pd = L->pd, ps = L->ps / 100, penv = L->penv;
  double ma = L->ma, md = L->md, ms = L->ms / 100;
  double sweepSamples = dmax(1, L->sweepMs * rate / 1000);
  double sweep = L->sweep, detune = L->detune / 100;
  int nroutes = v->nroutes;
  double *dv = v->dv, *srcv = v->srcv;
  bool modCutRes = 0, envModOn = 0;
  for (int i = 1; i <= nroutes; i++) {
    int d = v->rd[i];
    if (d >= 3 && d <= 5) modCutRes = 1; else if (d >= 22) envModOn = 1;
  }
  double sus0 = sus;
  bool filterOn = L->fon && (ftype != 1 || fmodel != 1 || cut0 < 100 || fenvAmt != 0 || drive0 > 0 || modCutRes
    || (menv != 0 && mdest == 5));

  const float *data = 0;
  double len = 0, pos = v->pos, ls = v->ls, le = v->le;
  bool loopOn = v->loopOn;
  int nva = 0;
  fmnet F;
  v->peak = 0;
  if (osc == 5 || osc == 6) {
    if (!v->smp) return 0;
    data = v->smp; len = v->smpLen;
  } else if (osc == 2 || osc == 3) {
    if (L->nf < 1 || !L->frames[0]) return 0;
  } else if (osc == 4) {
    if (!v->fmInit) {
      for (int j = 1; j <= 8; j++) { v->fph[j] = 0; v->fo1[j] = 0; v->fo2[j] = 0; v->oe[j] = 0; v->ost[j] = 1; v->ors[j] = 0; }
      v->fmInit = 1;
    }
    fmSetup(L, &F);
  } else {
    for (int j = 1; j <= 6; j++) if (L->vaOn[j] && L->vaLevel[j] > 0) nva++;
  }
  double phase = v->phase;
  double peak = 0;
  int k0 = 0;

  while (k0 < n) {
    int m = n - k0 < 16 ? n - k0 : 16;
    double efa = fa, efd = fd, efs = fs, epa = pa, epd = pd, eps = ps, ema = ma, emd = md, ems = ms;
    if (envModOn) {
      att = 1 / dmax(1, envMod(L->a, 1, dv[22]) * rate / 1000);
      sus = envMod(L->s, 3, dv[24]) / 100;
      dec = (1 - sus) / dmax(1, envMod(L->d, 2, dv[23]) * rate / 1000);
      if (stage == 3 && dv[24] != 0) env = sus;
      if (stage == 4 && v->relLvl >= 0 && dv[25] != 0) {
        relStep = v->relLvl / dmax(1, envMod(L->r, 4, dv[25]) * rate / 1000); v->relStep = relStep;
      }
      efa = envMod(fa, 1, dv[26]); efd = envMod(fd, 2, dv[27]); efs = envMod(fs * 100, 3, dv[28]) / 100;
      epa = envMod(pa, 1, dv[30]); epd = envMod(pd, 2, dv[31]); eps = envMod(ps * 100, 3, dv[32]) / 100;
      ema = envMod(ma, 1, dv[34]); emd = envMod(md, 2, dv[35]); ems = envMod(ms * 100, 3, dv[36]) / 100;
      if (v->fst == 3 && dv[28] != 0) v->fe = efs;
      if (v->pst == 3 && dv[32] != 0) v->pe = eps;
      if (v->mst == 3 && dv[36] != 0) v->me = ems;
      if (v->fst == 4 && v->frl >= 0 && dv[29] != 0) v->frs = v->frl / dmax(1, envMod(L->fr, 4, dv[29]) / bm);
      if (v->pst == 4 && v->prl >= 0 && dv[33] != 0) v->prs = v->prl / dmax(1, envMod(L->pr, 4, dv[33]) / bm);
      if (v->mst == 4 && v->mrl >= 0 && dv[37] != 0) v->mrs = v->mrl / dmax(1, envMod(L->mr, 4, dv[37]) / bm);
    }
    envStep(&v->fe, &v->fst, v->frs, efa, efd, efs, bm);
    envStep(&v->pe, &v->pst, v->prs, epa, epd, eps, bm);
    envStep(&v->me, &v->mst, v->mrs, ema, emd, ems, bm);
    double fe = v->fe, pe = v->pe, me = v->me;
    double age = v->sweepT;
    if (nroutes > 0) {
      double tms = age * 1000 / rate;
      for (int k = 1; k <= 6; k++) if (v->luse[k]) srcv[k] = lfoStep(v, L, k, bm, dv[9 + k], tms);
      srcv[7] = env; srcv[8] = fe; srcv[9] = pe; srcv[10] = me;
      for (int j = 1; j <= 37; j++) dv[j] = 0;
      for (int i = 1; i <= nroutes; i++) dv[v->rd[i]] += srcv[v->rs[i]] * v->ra[i];
    }
    double mod = menv * me;
    double sw = 0;
    if (sweep != 0 && age < sweepSamples) sw = sweep * (1 - age / sweepSamples);
    double p = v->pitch + v->tr + v->arpOff + v->vibOff + sw + detune + penv * pe;
    if (mdest == 4) p += mod;
    if (nroutes > 0) p += dv[1] * 12 + dv[2];
    double lvl = baseVol;
    if (mdest == 2) lvl *= dmax(0, 1 + mod);
    double pan = v->pan;
    if (mdest == 3) pan += mod * 0.5;
    if (nroutes > 0) {
      if (dv[6] != 0) lvl *= dmax(0, 1 + dv[6]);
      pan += dv[7] * 0.5;
    }
    pan = dmin(1, dmax(0, pan));
    if (mon) {
      mon->n++;
      if (nroutes > 0) for (int j = 1; j <= 37; j++) mon->dv[j] = dv[j];
      else for (int j = 1; j <= 37; j++) mon->dv[j] = 0;
      mon->md = mod; mon->fet = fenvAmt * fe; mon->amp = env;
      mon->scan = L->wtScan * scanProgress(L->wtScanMode, age / dmax(1, L->wtScanMs * rate / 1000));
    }
    double lg = dmin(1, 2 * (1 - pan)) * lvl * master;
    double rg = dmin(1, 2 * pan) * lvl * master;
    v->sweepT = age + m;
    bool ended = 0;

    if (osc == 6) {
      grainBlock(v, L, data, len, v->smpRate, rate, p, mdest == 1 ? mod : 0, nroutes > 0 ? dv[8] : 0, m);
    } else if (osc == 5) {
      double inc = dexp2((p - v->root + v->tune / 100) / 12) * v->smpRate / rate;
      for (int k = 0; k < m; k++) {
        double ip = dfloor(pos);
        if (loopOn) {
          if (ip > le) {
            double span = le - ls + 1;
            while (ip > le) { pos -= span; ip = dfloor(pos); }
          }
        } else if (ip > len) {
          ended = 1;
          for (int j = k; j < m; j++) S[j] = 0;
          break;
        }
        int ii = (int)ip;
        double a = data[ii];
        S[k] = a + (data[ii + 1] - a) * (pos - ip);
        pos += inc;
      }
    } else if (osc == 4 || osc == 2 || osc == 3) {
      double f = BASE_FREQ * dexp2((p - 48) / 12);
      if (osc == 4) {
        double fbm = 0;
        if (mdest == 6) fbm += mod;
        if (nroutes > 0) fbm += dv[9];
        fmBlock(v, L, &F, f, rate, bm, fbm, m);
      } else {
        double inc = f / rate;
        const float *A, *B;
        double ff;
        if (L->additive) { A = B = L->frames[0]; ff = 0; }
        else {
          int nf = L->nf;
          double wp = L->wtPos + L->wtScan * scanProgress(L->wtScanMode, age / dmax(1, L->wtScanMs * rate / 1000));
          if (mdest == 1) wp += mod * 100;
          if (nroutes > 0) wp += dv[8] * 100;
          wp = dmin(100, dmax(0, wp));
          double fp = wp / 100 * (nf - 1);
          int fi = (int)dfloor(fp);
          ff = fp - fi;
          A = L->frames[fi]; B = L->frames[fi + 1 < nf ? fi + 1 : nf - 1];
        }
        for (int k = 0; k < m; k++) {
          phase += inc;
          if (phase >= 1) phase -= dfloor(phase);
          double x = phase * 256;
          int i = (int)x;
          double fr = x - i;
          double a = A[i] + (A[i + 1] - A[i]) * fr;
          if (ff > 0) {
            double b = B[i] + (B[i + 1] - B[i]) * fr;
            a = a + (b - a) * ff;
          }
          S[k] = a * 0.7;
        }
      }
    } else if (osc == 7) {
      /* MORPH: the oscillators that are on, morphed one into the next (engine.lua, step for step) */
      double f = BASE_FREQ * dexp2((p - 48) / 12);
      double u = morphProgress(L->morphMode, L->morphPos / 100, age / dmax(1, L->morphMs * rate / 1000));
      if (mdest == 1) u += mod;
      if (nroutes > 0) u += dv[8];
      bool cyc = L->morphMode == 3 || L->morphMode == 4;
      if (cyc) u = u - dfloor(u); else u = dmin(1, dmax(0, u));
      if (mon) mon->scan = u;
      int ja = 0, jb = 0;
      double wa = 0, wb = 0;
      if (nva > 0) {
        double x = cyc ? u * nva : u * (nva - 1);
        int a = (int)dfloor(x);
        double fr = x - a;
        if (cyc) a = a % nva;
        if (a >= nva - 1 && !cyc) { a = nva - 1; fr = 0; }
        int b = cyc ? (a + 1) % nva : (a + 1 < nva - 1 ? a + 1 : nva - 1);
        int k = 0;
        for (int j = 1; j <= 6; j++) {
          if (L->vaOn[j] && L->vaLevel[j] > 0) {
            if (k == a) ja = j;
            if (k == b) jb = j;
            k++;
          }
        }
        wa = 1 - fr; wb = fr;
        if (ja == jb) { wa = 1; wb = 0; }
      }
      bool first = 1;
      for (int j = 1; j <= 6; j++) {
        if (L->vaOn[j] && L->vaLevel[j] > 0) {
          double fj = f * dexp2((L->vaCoarse[j] + L->vaFine[j] / 100) / 12);
          double inc = L->vaWave[j] == 7 ? dmin(1, fj * 16 / rate) : fj / rate;
          double w = (j == ja ? wa : 0) + (j == jb ? wb : 0);
          if (w > 0) {
            vaPass(L->vaWave[j], m, &v->ph[j], inc, L->vaLevel[j] / 100 * w, &v->nz[j], !first, L->vaTab[j]);
            first = 0;
          } else {
            double q = v->ph[j] + inc * m;
            v->ph[j] = q - dfloor(q);
          }
        }
      }
      if (first) for (int k = 0; k < m; k++) S[k] = 0;
    } else {
      double f = BASE_FREQ * dexp2((p - 48) / 12);
      double scale = nva > 0 ? 1 / dsqrt(nva) : 0;
      bool first = 1;
      for (int j = 1; j <= 6; j++) {
        if (L->vaOn[j] && L->vaLevel[j] > 0) {
          double fj = f * dexp2((L->vaCoarse[j] + L->vaFine[j] / 100) / 12);
          double inc = L->vaWave[j] == 7 ? dmin(1, fj * 16 / rate) : fj / rate;
          vaPass(L->vaWave[j], m, &v->ph[j], inc, L->vaLevel[j] / 100 * scale, &v->nz[j], !first, L->vaTab[j]);
          first = 0;
        }
      }
      if (first) for (int k = 0; k < m; k++) S[k] = 0;
    }

    int fmode = 0;
    double a1 = 0, a2 = 0, a3 = 0, kq = 0, G = 0, lk = 0, dg = 0, dn = 0, b1 = 0, b2 = 0, b3 = 0;
    if (filterOn) {
      double c = cut0 + fenvAmt * fe + ktrack * (p - 48) * 12.5 / 12;
      double r = res0, dr = drive0;
      if (mdest == 5) c += mod * 100;
      if (nroutes > 0) { c += dv[3] * 100; r += dv[4] * 100; dr += dv[5] * 100; }
      c = dmin(100, dmax(0, c)); r = dmin(100, dmax(0, r)) / 100; dr = dmin(100, dmax(0, dr)) / 100;
      if (dr > 0) { dg = 1 + dr * 7; dn = 1 / (1 + dr * 1.2); }
      if (c < 100 || ftype != 1 || fmodel != 1) {
        fmode = fmodel;
        double fc = dmin(rate * 0.45, 40 * dexp2(c / 100 * 8));
        double g = dtan(PI * fc / rate);
        if (fmodel == 3) { G = g / (1 + g); lk = 3.9 * r; }
        else {
          kq = fmodel == 4 ? 2 - 1.96 * r : 2 - 1.9 * r;
          a1 = 1 / (1 + g * (g + kq)); a2 = g * a1; a3 = g * a2;
          b1 = 1 / (1 + g * (g + 1.414)); b2 = g * b1; b3 = g * b2;
        }
      }
    }

    for (int k = 0; k < m; k++) {
      if (stage == 1) { env += att; if (env >= 1) { env = 1; stage = 2; } }
      else if (stage == 2) { env -= dec; if (env <= sus) { env = sus; stage = 3; } }
      else if (stage == 4) { env -= relStep; if (env <= 0) { env = 0; stage = 0; } }
      if (stage == 3 && sus0 <= 0) stage = 0;
      if (stage == 0) break;
      double s = S[k];
      if (dg != 0) s = sat(s * dg) * dn;
      if (fmode == 1 || fmode == 2 || fmode == 4) {
        double v3 = s - ic2;
        double v1 = a1 * ic1 + a2 * v3;
        double v2 = ic2 + a2 * ic1 + a3 * v3;
        ic1 = 2 * v1 - ic1;
        ic2 = 2 * v2 - ic2;
        if (fmode == 4) ic1 = sat(ic1);
        double x = s;
        if (ftype == 1) s = v2; else if (ftype == 2) s = x - kq * v1 - v2;
        else if (ftype == 3) s = v1; else s = x - kq * v1;
        if (fmode == 2) {
          v3 = s - ic4;
          v1 = b1 * ic3 + b2 * v3;
          v2 = ic4 + b2 * ic3 + b3 * v3;
          ic3 = 2 * v1 - ic3;
          ic4 = 2 * v2 - ic4;
          x = s;
          if (ftype == 1) s = v2; else if (ftype == 2) s = x - 1.414 * v1 - v2;
          else if (ftype == 3) s = v1 * 1.414; else s = x - 1.414 * v1;
        }
      } else if (fmode == 3) {
        double u = sat((s - lk * lz) * (1 + lk * 0.25));
        double t = (u - ic1) * G; double y1 = t + ic1; ic1 = y1 + t;
        t = (y1 - ic2) * G; double y2 = t + ic2; ic2 = y2 + t;
        t = (y2 - ic3) * G; double y3 = t + ic3; ic3 = y3 + t;
        t = (y3 - ic4) * G; double y4 = t + ic4; ic4 = y4 + t;
        lz = y4;
        if (ftype == 1) s = y4;
        else if (ftype == 2) s = u - 4 * y1 + 6 * y2 - 4 * y3 + y4;
        else if (ftype == 3) s = 4 * (y2 - 2 * y3 + y4);
        else s = u - 2 * (y1 - y2);
      }
      s *= env;
      int idx = k0 + k;
      outL[idx] += (float)(s * lg);
      outR[idx] += (float)(s * rg);
      if (s > peak) peak = s; else if (-s > peak) peak = -s;
    }
    if (ended) stage = 0;
    if (stage == 0) break;
    k0 += m;
  }

  v->env = env; v->stage = stage; v->phase = phase; v->pos = pos;
  if (ic1 != ic1 || ic2 != ic2 || ic3 != ic3 || ic4 != ic4 || lz != lz) ic1 = ic2 = ic3 = ic4 = lz = 0;
  v->ic1 = ic1; v->ic2 = ic2; v->ic3 = ic3; v->ic4 = ic4; v->lz = lz;
  v->peak = peak;
  return stage;
}

/* ------------------------------------------------------------------ effects (afx.lua) */

enum { FX_OFF, FX_DRIVE, FX_RING, FX_CRUSH, FX_CHORUS, FX_FLANGER, FX_PHASER, FX_DELAY, FX_REVERB, FX_COMP, FX_EQ, FX_TREM,
       FX_HALL };

/* HALL: the Griesinger reverb topology from Dattorro's paper (4 allpass diffusers, then a loop of
   2 x (2 allpasses + 1 delay) with slowly modulated delays), ported from Mutable Instruments Rings
   (rings/dsp/fx/reverb.h + fx_engine.h, Copyright 2014 Emilie Gillet, MIT licence: licenses/LICENSE.MutableInstruments.txt).
   Delay lengths scaled from 48 kHz to the engine rate; afx.lua hallGeo / "hall" is the same, step for step.
   Line k (0..9): ap1-4 in st->ao/an[0..3], dap1a dap1b del1 dap2a dap2b del2 in st->co/cn[0..5]. */
static const int HALL_LEN[10] = { 150, 214, 319, 527, 2182, 2690, 4501, 2525, 2197, 6312 };
static int hallGeo(double rate, int *base, int *len) {
  double sc = rate / 48000;
  int off = 0;
  for (int k = 0; k < 10; k++) {
    int n = (int)dfloor(HALL_LEN[k] * sc + 0.5);
    if (n < 2) n = 2;
    len[k] = n; base[k] = off;
    off += n + 1;
  }
  int size = 1;
  while (size < off + 2) size *= 2;
  return size;
}

static const int REV_C[4] = { 558, 594, 638, 678 };
static const int REV_A[2] = { 278, 220 };

/* floats the effect needs in buffer `which` (1 or 2) */
EXPORT int ds_fx_size(int type, double rate, int which) {
  if (type == FX_CHORUS || type == FX_FLANGER) return 2048 + 1;
  if (type == FX_DELAY) return (int)dfloor(rate * 1.6) + 1;
  if (type == FX_HALL) {
    if (which == 2) return 0;
    int base[10], len[10];
    return hallGeo(rate, base, len) + 1;
  }
  if (type == FX_REVERB) {
    if (which == 2) return (int)dfloor(rate * 0.11) + 1;
    int t = 0;
    for (int side = 0; side < 2; side++) {
      for (int k = 0; k < 4; k++) t += REV_C[k] + side * 12 + 1;
      for (int k = 0; k < 2; k++) t += REV_A[k] + side * 12 + 1;
    }
    return t;
  }
  return 0;
}

/* fresh state (AFX.newState); b1, b2 hold ds_fx_size floats each (zeroed) */
EXPORT void ds_fx_init(ds_fx *st, int type, double rate, float *b1, float *b2) {
  char *p = (char *)st;
  for (unsigned i = 0; i < sizeof(ds_fx); i++) p[i] = 0;
  st->type = type; st->b1 = b1; st->b2 = b2;
  st->gain = 1; st->key = -1;
  if (type == FX_CHORUS || type == FX_FLANGER) st->size = 2048;
  else if (type == FX_DELAY) st->size = (int)dfloor(rate * 1.6);
  else if (type == FX_REVERB) {
    int off = 0, c = 0, a = 0;
    for (int side = 0; side < 2; side++) {
      for (int k = 0; k < 4; k++) { int n = REV_C[k] + side * 12; st->co[c] = off; st->cn[c] = n; off += n + 1; c++; }
      for (int k = 0; k < 2; k++) { int n = REV_A[k] + side * 12; st->ao[a] = off; st->an[a] = n; off += n + 1; a++; }
    }
    st->presize = (int)dfloor(rate * 0.11);
  } else if (type == FX_HALL) {
    int base[10], len[10];
    st->size = hallGeo(rate, base, len);
    for (int k = 0; k < 4; k++) { st->ao[k] = base[k]; st->an[k] = len[k]; }
    for (int k = 0; k < 6; k++) { st->co[k] = base[k + 4]; st->cn[k] = len[k + 4]; }
    st->hl = 1; st->hr = 1;              /* LFO values (cos 0) */
  }
}

static void biquad(double *f, int kind, double fc, double db, double rate) {
  double A = dpow(10, db / 40);
  double w0 = TWO_PI * fc / rate;
  double cw = dcos(w0), sw = dsin(w0);
  double b0, b1, b2, a0, a1, a2;
  if (kind == 2) {
    double alpha = sw / (2 * 0.9);
    b0 = 1 + alpha * A; b1 = -2 * cw; b2 = 1 - alpha * A;
    a0 = 1 + alpha / A; a1 = -2 * cw; a2 = 1 - alpha / A;
  } else {
    double alpha = sw / 2 * SQRT2;
    double sa = 2 * dsqrt(A) * alpha;
    if (kind == 1) {
      b0 = A * ((A + 1) - (A - 1) * cw + sa);
      b1 = 2 * A * ((A - 1) - (A + 1) * cw);
      b2 = A * ((A + 1) - (A - 1) * cw - sa);
      a0 = (A + 1) + (A - 1) * cw + sa;
      a1 = -2 * ((A - 1) + (A + 1) * cw);
      a2 = (A + 1) + (A - 1) * cw - sa;
    } else {
      b0 = A * ((A + 1) + (A - 1) * cw + sa);
      b1 = -2 * A * ((A - 1) + (A + 1) * cw);
      b2 = A * ((A + 1) + (A - 1) * cw - sa);
      a0 = (A + 1) - (A - 1) * cw + sa;
      a1 = 2 * ((A - 1) - (A + 1) * cw);
      a2 = (A + 1) - (A - 1) * cw - sa;
    }
  }
  f[0] = b0 / a0; f[1] = b1 / a0; f[2] = b2 / a0; f[3] = a1 / a0; f[4] = a2 / a0;
}

static const double SYNC_BEATS[13] = { 0.125, 1 / 6., 0.25, 1 / 3., 0.375, 0.5, 2 / 3., 0.75, 1, 1.5, 2, 3, 4 };

static void fxProcess(int t, double fmix, const double *P, ds_fx *st, float *bl, float *br, int n,
                      double rate, double bpm, double freq, double mixMod) {
  double mix = dmin(1, dmax(0, fmix / 100 + mixMod));
  if (mix <= 0) return;
  double dry = 1 - mix;
  double p1 = P[1] / 100, p2 = P[2] / 100, p3 = P[3] / 100, p4 = P[4] / 100;

  if (t == FX_DRIVE) {
    double g = 1 + p1 * p1 * 40;
    double lpc = 1 - dexp(-TWO_PI * (400 * dexp2(p2 * 5.5)) / rate);
    double out = p4 * 1.5 / (1 + p1 * 0.6);
    int mode = p3 < 0.34 ? 1 : (p3 < 0.67 ? 2 : 3);
    double lpl = st->lpl, lpr = st->lpr;
    for (int i = 0; i < n; i++) {
      double l = bl[i] * g, r = br[i] * g;
      if (mode == 1) { l = sat(l); r = sat(r); }
      else if (mode == 2) { l = dmax(-0.7, dmin(0.7, l)); r = dmax(-0.7, dmin(0.7, r)); }
      else { l = dsin(l * 1.4); r = dsin(r * 1.4); }
      lpl += (l - lpl) * lpc; lpr += (r - lpr) * lpc;
      bl[i] = (float)(bl[i] * dry + lpl * out * mix);
      br[i] = (float)(br[i] * dry + lpr * out * mix);
    }
    st->lpl = lpl; st->lpr = lpr;

  } else if (t == FX_RING) {
    double f = p2 >= 0.5 ? freq * 0.25 * dexp2(p1 * 5) : 20 * dexp2(p1 * 7);
    double inc = f / rate, ph = st->ph, sq = p3;
    for (int i = 0; i < n; i++) {
      ph += inc; if (ph >= 1) ph -= 1;
      double s = dsin(ph * TWO_PI);
      double m = s * (1 - sq) + (s >= 0 ? 1 : -1) * sq;
      bl[i] = (float)(bl[i] * dry + bl[i] * m * mix);
      br[i] = (float)(br[i] * dry + br[i] * m * mix);
    }
    st->ph = ph;

  } else if (t == FX_CRUSH) {
    double levels = dexp2(16 - p1 * 14) / 2;
    double step = 1 + dfloor(p2 * 31);
    double hold = st->hold, hl = st->hl, hr = st->hr;
    for (int i = 0; i < n; i++) {
      hold -= 1;
      if (hold <= 0) {
        hold = step;
        hl = dfloor(bl[i] * levels + 0.5) / levels;
        hr = dfloor(br[i] * levels + 0.5) / levels;
      }
      bl[i] = (float)(bl[i] * dry + hl * mix);
      br[i] = (float)(br[i] * dry + hr * mix);
    }
    st->hold = hold; st->hl = hl; st->hr = hr;

  } else if (t == FX_CHORUS || t == FX_FLANGER) {
    float *B = st->b1, *C = st->b2;
    int size = st->size, w = st->w;
    double ph = st->ph, hz, base, depth, fb, off;
    if (t == FX_CHORUS) {
      hz = 0.05 * dpow(100, p1);
      base = (5 + p3 * 25) * rate / 1000;
      depth = p2 * 8 * rate / 1000;
      fb = 0; off = p4 * 0.5;
    } else {
      hz = 0.02 * dpow(150, p1);
      base = (0.5 + p4 * 7.5) * rate / 1000;
      depth = base * 0.95 * p2;
      fb = p3 * 0.9; off = 0.25;
    }
    double inc = hz / rate;
    for (int i = 0; i < n; i++) {
      ph += inc; if (ph >= 1) ph -= 1;
      double dl = base + depth * (0.5 + 0.5 * dsin(ph * TWO_PI));
      double dr = base + depth * (0.5 + 0.5 * dsin((ph + off) * TWO_PI));
      double rp = w - dl; if (rp < 0) rp += size;
      int ri = (int)dfloor(rp); double fr = rp - ri; int rj = ri + 1; if (rj >= size) rj = 0;
      double yl = B[ri] + (B[rj] - B[ri]) * fr;
      rp = w - dr; if (rp < 0) rp += size;
      ri = (int)dfloor(rp); fr = rp - ri; rj = ri + 1; if (rj >= size) rj = 0;
      double yr = C[ri] + (C[rj] - C[ri]) * fr;
      double l = bl[i], r = br[i];
      B[w] = (float)(l + yl * fb);
      C[w] = (float)(r + yr * fb);
      w++; if (w >= size) w = 0;
      bl[i] = (float)(l * dry + yl * mix);
      br[i] = (float)(r * dry + yr * mix);
    }
    st->w = w; st->ph = ph;

  } else if (t == FX_PHASER) {
    int stages = 2 + (int)dfloor(p4 * 5 + 0.5) * 2;
    double hz = 0.05 * dpow(80, p1);
    double fb = p3 * 0.85;
    double *zl = st->zl, *zr = st->zr;
    double ph = st->ph, fl = st->fl, fr = st->fr;
    int k = 0;
    while (k < n) {
      int m = n - k < 16 ? n - k : 16;
      ph += hz * m / rate; if (ph >= 1) ph -= dfloor(ph);
      double sweep = 0.5 + 0.5 * dsin(ph * TWO_PI);
      double fc = 200 * dexp2(sweep * p2 * 5 + (1 - p2) * 2);
      double tg = dtan(PI * dmin(fc, rate * 0.45) / rate);
      double a = (tg - 1) / (tg + 1);
      for (int i = k; i < k + m; i++) {
        double x = bl[i] + fl * fb;
        for (int s = 1; s <= stages; s++) { double y = a * x + zl[s]; zl[s] = x - a * y; x = y; }
        fl = x;
        double y2 = br[i] + fr * fb;
        for (int s = 1; s <= stages; s++) { double y = a * y2 + zr[s]; zr[s] = y2 - a * y; y2 = y; }
        fr = y2;
        bl[i] = (float)(bl[i] * (1 - mix * 0.5) + x * mix * 0.5);
        br[i] = (float)(br[i] * (1 - mix * 0.5) + y2 * mix * 0.5);
      }
      k += m;
    }
    st->ph = ph; st->fl = fl; st->fr = fr;
    if (fl != fl || fr != fr) { st->fl = 0; st->fr = 0; for (int s = 1; s <= 12; s++) { zl[s] = 0; zr[s] = 0; } }

  } else if (t == FX_DELAY) {
    float *B = st->b1, *C = st->b2;
    int size = st->size;
    double d;
    if (p4 >= 0.5) {
      int idx = (int)dfloor(p1 * 12 + 0.5);
      d = SYNC_BEATS[idx] * 60 / dmax(30, bpm) * rate;
    } else d = (10 + 990 * p1 * p1) * rate / 1000;
    int di = (int)dmax(1, dmin(size - 2, dfloor(d)));
    double fb = p2 * 0.92;
    double lpc = 1 - dexp(-TWO_PI * (800 * dexp2(p3 * 4)) / rate);
    int w = st->w;
    double lpl = st->lpl, lpr = st->lpr;
    double wet = mix > 0.5 ? mix - 0.5 : 0;
    for (int i = 0; i < n; i++) {
      int ri = w - di; if (ri < 0) ri += size;
      double yl = B[ri], yr = C[ri];
      lpl += (yl - lpl) * lpc;
      lpr += (yr - lpr) * lpc;
      double l = bl[i], r = br[i];
      B[w] = (float)((l + r) * 0.5 + lpr * fb);
      C[w] = (float)(lpl * fb);
      w++; if (w >= size) w = 0;
      bl[i] = (float)(l + yl * mix - l * wet);
      br[i] = (float)(r + yr * mix - r * wet);
    }
    st->w = w; st->lpl = lpl; st->lpr = lpr;

  } else if (t == FX_HALL) {
    double krt = 0.35 + 0.63 * p1, klp = 0.95 - 0.7 * p2, kap = 0.45 + 0.3 * p3, mamp = p4;
    float *B = st->b1;
    int size = st->size, M = size - 1;
    double sc = rate / 48000;
    double o2 = 6261 * sc, a2 = 50 * sc * mamp, o1 = 4460 * sc, a1 = 40 * sc * mamp;
    int w = st->w;
    double lp1 = st->lpl, lp2 = st->lpr, ph1 = st->ph, ph2 = st->fl, v1 = st->hl, v2 = st->hr;
    double d1 = 0.5 * 32 / rate, d2 = 0.3 * 32 / rate;
    int b1 = st->ao[0], b2 = st->ao[1], b3 = st->ao[2], b4 = st->ao[3];
    int t1 = b1 + st->an[0] - 1, t2 = b2 + st->an[1] - 1, t3 = b3 + st->an[2] - 1, t4 = b4 + st->an[3] - 1;
    int b5 = st->co[0], b6 = st->co[1], b7 = st->co[2], b8 = st->co[3], b9 = st->co[4], b10 = st->co[5];
    int t5 = b5 + st->cn[0] - 1, t6 = b6 + st->cn[1] - 1, t8 = b8 + st->cn[3] - 1, t9 = b9 + st->cn[4] - 1;
    for (int i = 0; i < n; i++) {
      double l = bl[i], r = br[i];
      w--; if (w < 0) w += size;
      if ((w & 31) == 0) {
        ph1 += d1; ph1 -= dfloor(ph1); v1 = dcos(TWO_PI * ph1);
        ph2 += d2; ph2 -= dfloor(ph2); v2 = dcos(TWO_PI * ph2);
      }
      double acc = (l + r) * 0.45, rd;   /* (Rings: 0.2) */
      rd = B[(w + t1) & M]; acc += rd * kap; B[(w + b1) & M] = (float)acc; acc = acc * -kap + rd;
      rd = B[(w + t2) & M]; acc += rd * kap; B[(w + b2) & M] = (float)acc; acc = acc * -kap + rd;
      rd = B[(w + t3) & M]; acc += rd * kap; B[(w + b3) & M] = (float)acc; acc = acc * -kap + rd;
      rd = B[(w + t4) & M]; acc += rd * kap; B[(w + b4) & M] = (float)acc; acc = acc * -kap + rd;
      double apout = acc;
      double off = o2 + a2 * v2;
      int oi = (int)dfloor(off);
      int ia = (w + oi + b10) & M;
      double a = B[ia];
      acc = apout + (a + (B[(ia + 1) & M] - a) * (off - oi)) * krt;
      lp1 += klp * (acc - lp1); acc = lp1;
      rd = B[(w + t5) & M]; acc += rd * -kap; B[(w + b5) & M] = (float)acc; acc = acc * kap + rd;
      rd = B[(w + t6) & M]; acc += rd * kap; B[(w + b6) & M] = (float)acc; acc = acc * -kap + rd;
      B[(w + b7) & M] = (float)acc;
      double wl = acc * 2;
      off = o1 + a1 * v1;
      oi = (int)dfloor(off);
      ia = (w + oi + b7) & M;
      a = B[ia];
      acc = apout + (a + (B[(ia + 1) & M] - a) * (off - oi)) * krt;
      lp2 += klp * (acc - lp2); acc = lp2;
      rd = B[(w + t8) & M]; acc += rd * kap; B[(w + b8) & M] = (float)acc; acc = acc * -kap + rd;
      rd = B[(w + t9) & M]; acc += rd * -kap; B[(w + b9) & M] = (float)acc; acc = acc * kap + rd;
      B[(w + b10) & M] = (float)acc;
      double wr = acc * 2;
      bl[i] = (float)(l * (1 - mix * 0.5) + wl * mix);
      br[i] = (float)(r * (1 - mix * 0.5) + wr * mix);
    }
    st->w = w; st->lpl = lp1; st->lpr = lp2; st->ph = ph1; st->fl = ph2; st->hl = v1; st->hr = v2;

  } else if (t == FX_REVERB) {
    double room = 0.70 + p1 * 0.28, damp = p2 * 0.6, width = p3;
    int ps = st->presize;
    int pre = (int)dfloor(p4 * (ps - 2));
    float *R = st->b1, *Pb = st->b2;
    int pw = st->pw;
    for (int i = 0; i < n; i++) {
      double l = bl[i], r = br[i];
      double x = (l + r) * 0.12;
      if (pre > 0) {
        Pb[pw] = (float)x;
        int ri = pw - pre; if (ri < 0) ri += ps;
        x = Pb[ri];
        pw++; if (pw >= ps) pw = 0;
      }
      double outL = 0, outR = 0;
      for (int k = 0; k < 8; k++) {
        float *b = R + st->co[k];
        int bi = st->ci[k];
        double y = b[bi];
        st->clp[k] = y * (1 - damp) + st->clp[k] * damp;
        b[bi] = (float)(x + st->clp[k] * room);
        bi++; if (bi >= st->cn[k]) bi = 0;
        st->ci[k] = bi;
        if (k < 4) outL += y; else outR += y;
      }
      for (int k = 0; k < 4; k++) {
        float *b = R + st->ao[k];
        int bi = st->ai[k];
        double bv = b[bi];
        double inp = k < 2 ? outL : outR;
        double y = -inp + bv;
        b[bi] = (float)(inp + bv * 0.5);
        bi++; if (bi >= st->an[k]) bi = 0;
        st->ai[k] = bi;
        if (k < 2) outL = y; else outR = y;
      }
      double wl = outL * (0.5 + width * 0.5) + outR * (0.5 - width * 0.5);
      double wr = outR * (0.5 + width * 0.5) + outL * (0.5 - width * 0.5);
      bl[i] = (float)(l * (1 - mix * 0.5) + wl * mix);
      br[i] = (float)(r * (1 - mix * 0.5) + wr * mix);
    }
    st->pw = pw;

  } else if (t == FX_COMP) {
    double thr = dpow(10, -p1 * 40 / 20);
    double ratio = 1 + p2 * 19;
    double att = 1 - dexp(-1 / dmax(1, (0.1 + p3 * p3 * 100) * rate / 1000));
    double rel = 1 - dexp(-1 / dmax(1, (10 + p4 * 990) * rate / 1000));
    double makeup = dpow(1 / thr, 0.3 * (1 - 1 / ratio));
    double env = st->env, gain = st->gain;
    int k = 0;
    while (k < n) {
      int m = n - k < 16 ? n - k : 16;
      double pk = 0;
      for (int i = k; i < k + m; i++) {
        double x = dabs(bl[i]); if (x > pk) pk = x;
        x = dabs(br[i]); if (x > pk) pk = x;
      }
      double co = pk > env ? att : rel;
      env += (pk - env) * (1 - dpow(1 - co, m));
      double target = 1;
      if (env > thr) target = dpow(env / thr, 1 / ratio - 1);
      double g0 = gain;
      gain = target * makeup;
      for (int i = k; i < k + m; i++) {
        double g = g0 + (gain - g0) * (i - k + 1) / m;
        bl[i] = (float)(bl[i] * dry + bl[i] * g * mix);
        br[i] = (float)(br[i] * dry + br[i] * g * mix);
      }
      k += m;
    }
    st->env = env; st->gain = gain;

  } else if (t == FX_EQ) {
    double key = P[1] * 1e6 + P[2] * 1e4 + P[3] * 100 + P[4];
    if (st->key != key) {
      st->key = key;
      biquad(st->eqc[0], 1, 200, (p1 - 0.5) * 24, rate);
      biquad(st->eqc[1], 2, 200 * dexp2(p4 * 4.6), (p2 - 0.5) * 24, rate);
      biquad(st->eqc[2], 3, 4000, (p3 - 0.5) * 24, rate);
    }
    for (int b = 0; b < 3; b++) {
      if (P[b + 1] == 50) continue;
      double *c = st->eqc[b], *s = st->eqs[b];
      double b0 = c[0], b1 = c[1], b2 = c[2], a1 = c[3], a2 = c[4];
      double x1 = s[0], x2 = s[1], y1 = s[2], y2 = s[3], u1 = s[4], u2 = s[5], v1 = s[6], v2 = s[7];
      for (int i = 0; i < n; i++) {
        double x = bl[i];
        double y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
        x2 = x1; x1 = x; y2 = y1; y1 = y;
        bl[i] = (float)y;
        x = br[i];
        y = b0 * x + b1 * u1 + b2 * u2 - a1 * v1 - a2 * v2;
        u2 = u1; u1 = x; v2 = v1; v1 = y;
        br[i] = (float)y;
      }
      if (y1 != y1 || v1 != v1) x1 = x2 = y1 = y2 = u1 = u2 = v1 = v2 = 0;
      s[0] = x1; s[1] = x2; s[2] = y1; s[3] = y2; s[4] = u1; s[5] = u2; s[6] = v1; s[7] = v2;
    }

  } else if (t == FX_TREM) {
    double hz = 0.1 * dpow(200, p1);
    double inc = hz / rate, ph = st->ph;
    for (int i = 0; i < n; i++) {
      ph += inc; if (ph >= 1) ph -= 1;
      double s = dsin(ph * TWO_PI);
      s = s * (1 - p4) + (s >= 0 ? 1 : -1) * p4;
      double gl = 1 - p2 * mix * (0.5 + 0.5 * s);
      double gr = 1 - p2 * mix * (0.5 + 0.5 * (s * (1 - 2 * p3)));
      bl[i] = (float)(bl[i] * gl);
      br[i] = (float)(br[i] * gr);
    }
    st->ph = ph;
  }
}

EXPORT void ds_unit_clear(ds_unit *u, int i0, int n) { zero(u->bl + i0, n); zero(u->br + i0, n); }

/* run a layer's effect chain on its FX unit and add the result to out (engine.lua runUnit); returns the peak */
EXPORT double ds_run_unit(ds_unit *u, const ds_layer *L, const ds_voice *x, float *outL, float *outR, int i0, int n,
                          int fresh, double rate, double bpm, double freq) {
  float *bl = u->bl + i0, *br = u->br + i0;
  outL += i0; outR += i0;
  if (!fresh) { zero(bl, n); zero(br, n); }
  double xl = u->dxl, xr = u->dxr, yl = u->dyl, yr = u->dyr;
  for (int i = 0; i < n; i++) {
    double a = bl[i], b = br[i];
    yl = a - xl + 0.995 * yl; xl = a;
    yr = b - xr + 0.995 * yr; xr = b;
    bl[i] = (float)yl; br[i] = (float)yr;
  }
  if (yl != yl || yr != yr) xl = xr = yl = yr = 0;
  u->dxl = xl; u->dxr = xr; u->dyl = yl; u->dyr = yr;
  for (int j = 1; j <= 6; j++) {
    int t = L->fxType[j];
    ds_fx *st = u->st[j];
    if (t != FX_OFF && st && st->type == t) {
      double mm = x && x->nroutes > 0 ? x->dv[15 + j] : 0;
      fxProcess(t, L->fxMix[j], L->fxP[j], st, bl, br, n, rate, bpm, freq, mm);
    }
  }
  double pk = 0;
  for (int i = 0; i < n; i++) {
    double l = bl[i], r = br[i];
    if (l != l || r != r) { l = 0; r = 0; u->bad = 1; }
    outL[i] += (float)l;
    outR[i] += (float)r;
    if (l > pk) pk = l; else if (-l > pk) pk = -l;
  }
  return pk;
}

/* ------------------------------------------------------------------ mixer */

EXPORT void ds_begin(ds_eng *e, int n) {
  zero(e->outL, n); zero(e->outR, n); zero(e->SL, n); zero(e->SR, n);
  for (int c = 0; c < NCH; c++) { zero(e->CL[c], n); zero(e->CR[c], n); }
}

static void filterCoefs(ds_eng *e, int c, double cut, double res) {
  double key = cut * 1000 + res;
  if (e->fkey[c] == key) return;
  e->fkey[c] = key;
  double fc = dmin(e->rate * 0.45, 40 * dexp2(cut / 100 * 8));
  double q = 0.707 + res / 100 * 7;
  double w0 = TWO_PI * fc / e->rate;
  double alpha = dsin(w0) / (2 * q);
  double cw = dcos(w0);
  double a0 = 1 + alpha;
  e->fb0[c] = (1 - cw) / 2 / a0;
  e->fb1[c] = (1 - cw) / a0;
  e->fb2[c] = e->fb0[c];
  e->fa1[c] = -2 * cw / a0;
  e->fa2[c] = (1 - alpha) / a0;
}

/* track mixer, master delay and clamp into outL/outR (engine.lua mix) */
EXPORT void ds_mixdown(ds_eng *e, int n) {
  float *L = e->outL, *R = e->outR, *SL = e->SL, *SR = e->SR;
  bool anySend = 0;
  for (int c = 0; c < NCH; c++) {
    e->proc[c] = 0;
    if (!(e->used[c] || e->ftail[c])) continue;
    e->proc[c] = 1;
    double g = e->g[c], gl = e->gl[c], gr = e->gr[c], send = e->send[c], cut = e->cut[c];
    float *cl = e->CL[c], *cr = e->CR[c];
    if (cut < 99.5) {
      filterCoefs(e, c, cut, e->res[c]);
      double b0 = e->fb0[c], b1 = e->fb1[c], b2 = e->fb2[c], a1 = e->fa1[c], a2 = e->fa2[c];
      double lx1 = e->lx1[c], lx2 = e->lx2[c], ly1 = e->ly1[c], ly2 = e->ly2[c];
      double rx1 = e->rx1[c], rx2 = e->rx2[c], ry1 = e->ry1[c], ry2 = e->ry2[c];
      for (int k = 0; k < n; k++) {
        double x = cl[k];
        double y = b0 * x + b1 * lx1 + b2 * lx2 - a1 * ly1 - a2 * ly2;
        lx2 = lx1; lx1 = x; ly2 = ly1; ly1 = y;
        cl[k] = (float)y;
        x = cr[k];
        y = b0 * x + b1 * rx1 + b2 * rx2 - a1 * ry1 - a2 * ry2;
        rx2 = rx1; rx1 = x; ry2 = ry1; ry1 = y;
        cr[k] = (float)y;
      }
      e->lx1[c] = lx1; e->lx2[c] = lx2; e->ly1[c] = ly1; e->ly2[c] = ly2;
      e->rx1[c] = rx1; e->rx2[c] = rx2; e->ry1[c] = ry1; e->ry2[c] = ry2;
      e->ftail[c] = e->used[c] || (ly1 * ly1 + ry1 * ry1) > 1e-10;
    } else {
      e->lx1[c] = e->lx2[c] = e->ly1[c] = e->ly2[c] = e->rx1[c] = e->rx2[c] = e->ry1[c] = e->ry2[c] = 0;
      e->ftail[c] = 0;
    }
    for (int k = 0; k < n; k++) {
      double l = cl[k] * gl, r = cr[k] * gr;
      L[k] += (float)l;
      R[k] += (float)r;
      if (send > 0) { SL[k] += (float)(l * send); SR[k] += (float)(r * send); }
    }
    if (send > 0 && g > 0) anySend = 1;
  }

  if ((anySend || e->delayTail) && e->DL) {
    float *DL = e->DL, *DR = e->DR;
    int size = e->dlen, d = e->ddel, w = e->dw;
    if (d > size - 1) d = size - 1;
    if (d < 1) d = 1;
    double fb = e->dfb, wet = e->dwet, energy = 0;
    for (int k = 0; k < n; k++) {
      int ri = w - d; if (ri < 0) ri += size;
      double dl = DL[ri], dr = DR[ri];
      L[k] += (float)(dl * wet);
      R[k] += (float)(dr * wet);
      DL[w] = (float)(SL[k] + dr * fb);
      DR[w] = (float)(SR[k] + dl * fb);
      energy += dl * dl + dr * dr;
      w++; if (w >= size) w = 0;
    }
    e->dw = w;
    if (anySend) e->sinceSend = 0; else e->sinceSend += n;
    e->delayTail = anySend || e->sinceSend < size || energy > 1e-7;
    if (!e->delayTail) { zero(DL, size); zero(DR, size); }
  }

  for (int k = 0; k < n; k++) {
    float l = L[k], r = R[k];
    if (l > 1) l = 1; else if (l < -1) l = -1;
    if (r > 1) r = 1; else if (r < -1) r = -1;
    if (l != l) l = 0;
    if (r != r) r = 0;
    L[k] = l; R[k] = r;
  }
}

/* interleaved 16-bit output for LOVE's SoundData */
EXPORT void ds_to_int16(const ds_eng *e, short *p, int n) {
  for (int i = 0; i < n; i++) {
    p[2 * i] = (short)(e->outL[i] * 32767);
    p[2 * i + 1] = (short)(e->outR[i] * 32767);
  }
}

/* ------------------------------------------------------------------ housekeeping */

EXPORT int ds_version(void) { initSint(); return DS_VERSION; }
EXPORT void ds_seed(double s) { rconst = s < 0; rng = (u64)(s * 4294967296.0) ^ 0x9E3779B97F4A7C15ULL; if (!rng) rng = 1; }
EXPORT int ds_maxn(void) { return MAXN; }
EXPORT int ds_sizes(int which) {
  switch (which) {
    case 1: return (int)sizeof(ds_layer);
    case 2: return (int)sizeof(ds_voice);
    case 3: return (int)sizeof(ds_mon);
    case 4: return (int)sizeof(ds_fx);
    case 5: return (int)sizeof(ds_unit);
    case 6: return (int)sizeof(ds_eng);
  }
  return 0;
}
/* test hooks for the math replacements */
EXPORT double ds_math(int f, double x, double y) {
  switch (f) {
    case 1: return dsin(x);
    case 2: return dcos(x);
    case 3: return dtan(x);
    case 4: return dexp2(x);
    case 5: return dlog2(x);
    case 6: return dpow(x, y);
    case 7: return dexp(x);
    case 8: return dfloor(x);
  }
  return 0;
}
