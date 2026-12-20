-- native.lua : loads DraconSynth's native DSP core (native/dscore.c, built by native/build.sh) through LuaJIT's FFI.
-- Returns { lib = <ffi library>, ffi = ffi, MAXN = n, path = "..." } or nil (no FFI, no library for this platform,
-- or DRACONSYNTH_LUA_ENGINE=1): the engine then runs its Lua code instead.
-- The structs must match dscore.c; the loader checks every size against the library's ds_sizes().

local okFFI, ffi = pcall(require, "ffi")
if not okFFI or not ffi then return nil end
if os.getenv("DRACONSYNTH_LUA_ENGINE") == "1" then return nil end

local CDEF = [[
typedef struct {
  int osc;
  double a, d, s, r;
  int mdest;
  double menv;
  double cut, fenv, res, drive, ktrack;
  int ftype, fmodel;
  bool fon;
  double fa, fd, fs, fr, pa, pd, ps, pr, penv, ma, md, ms, mr;
  double sweepMs, sweep, detune;
  double wtPos, wtScan, wtScanMs;
  int wtScanMode;
  int nf;
  bool additive;
  float *frames[64];
  bool vaOn[7];
  int vaWave[7];
  double vaLevel[7], vaCoarse[7], vaFine[7];
  double opRatio[9], opFine[9], opA[9], opD[9], opS[9], opR[9];
  int opWave[9];
  bool fmUsed[9];
  double fmMx[9][9], fmOut[9];
  int lfoWave[7];
  int lfoMode[7];
  double lfoHz[7], lfoDelay[7], lfoFade[7];
  int fxType[7];
  double fxMix[7], fxP[7][5];
  float *vaTab[7];
  double grPos, grSpray, grSize, grDens, grJit, grScan, grRev;
  int grWin;
  double morphPos, morphMs;
  int morphMode;
} ds_layer;

typedef struct {

  double pitch, tr, arpOff, vibOff, vol, rel, rgain, pan, root, tune;

  double env, relStep, relLvl;
  int stage;

  double phase, pos;
  bool loopOn;
  double ls, le;
  float *smp;
  double smpLen, smpRate;

  double fe, frs, frl, pe, prs, prl, me, mrs, mrl;
  int fst, pst, mst;
  double ic1, ic2, ic3, ic4, lz, sweepT, peak;
  double ph[7], nz[7];
  bool fmInit;
  double fph[9], fo1[9], fo2[9], oe[9], ors[9];
  int ost[9];

  int nroutes;
  int rs[257], rd[257];
  double ra[257];
  double dv[38], srcv[14];
  double lph[7], lsh0[7], lsh1[7];
  bool ldone[7], luse[7];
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
  float bl[2048], br[2048];
  double dxl, dxr, dyl, dyr;
  ds_fx *st[7];
  int bad;
} ds_unit;

typedef struct {
  float CL[16][2048], CR[16][2048];
  float outL[2048], outR[2048], SL[2048], SR[2048];

  bool used[16];
  double g[16], gl[16], gr[16], send[16], cut[16], res[16];

  double fkey[16], fb0[16], fb1[16], fb2[16], fa1[16], fa2[16];
  double lx1[16], lx2[16], ly1[16], ly2[16], rx1[16], rx2[16], ry1[16], ry2[16];
  bool ftail[16], proc[16];

  float *DL, *DR;
  int dlen, dw, ddel, sinceSend;
  double dfb, dwet;
  bool delayTail;
  double rate;
} ds_eng;


int ds_version(void);
void ds_seed(double s);
int ds_maxn(void);
int ds_sizes(int which);
double ds_math(int f, double x, double y);
int ds_render_voice(ds_voice *v, const ds_layer *L, float *outL, float *outR, int i0, int n,
                    double master, ds_mon *mon, double rate);
int ds_fx_size(int type, double rate, int which);
void ds_fx_init(ds_fx *st, int type, double rate, float *b1, float *b2);
void ds_unit_clear(ds_unit *u, int i0, int n);
double ds_run_unit(ds_unit *u, const ds_layer *L, const ds_voice *x, float *outL, float *outR, int i0, int n,
                   int fresh, double rate, double bpm, double freq);
void ds_begin(ds_eng *e, int n);
void ds_mixdown(ds_eng *e, int n);
void ds_to_int16(const ds_eng *e, short *p, int n);
]]

local VERSION = 5

local ok = pcall(ffi.cdef, CDEF)
if not ok then return nil end

local function libName()
  local os_, arch = jit and jit.os, jit and jit.arch
  if os_ == "Linux" and arch == "x64" then return "libdscore-linux-x64.so" end
  if os_ == "Linux" and arch == "arm64" then return "libdscore-linux-arm64.so" end
  if os_ == "Windows" and arch == "x64" then return "dscore-windows-x64.dll" end
  return nil
end

local function exists(p)
  local f = io.open(p, "rb")
  if f then f:close() return true end
  return false
end

-- folders that may hold the library, best first
local function candidates(name)
  local list = {}
  local env = os.getenv("DRACONSYNTH_NATIVE")
  if env and env ~= "" then list[#list + 1] = env .. "/" .. name end
  local lf = love and love.filesystem
  if lf then
    local src = lf.getSource and lf.getSource()
    if src and lf.isFused and not lf.isFused() then list[#list + 1] = src .. "/native/" .. name end
    local base = lf.getSourceBaseDirectory and lf.getSourceBaseDirectory()
    if base then
      list[#list + 1] = base .. "/" .. name                 -- next to a fused DraconSynth.exe
      list[#list + 1] = base .. "/native/" .. name
    end
  end
  -- plain LuaJIT (tools, tests): next to this file
  local info = debug.getinfo(1, "S")
  local here = info and info.source and info.source:match("^@(.*[/\\])") or "./"
  list[#list + 1] = here .. "native/" .. name
  return list
end

-- the library inside a .love / fused archive: copy it to the save folder, where the system can load it
local function extracted(name)
  local lf = love and love.filesystem
  if not (lf and lf.getInfo and lf.getInfo("native/" .. name)) then return nil end
  local data = lf.read("native/" .. name)
  if not data then return nil end
  local dest = "native-" .. VERSION .. "-" .. name
  local cur = lf.getInfo(dest) and lf.read(dest)
  if cur ~= data then
    if not lf.write(dest, data) then return nil end
  end
  return lf.getSaveDirectory() .. "/" .. dest
end

local function try(path)
  if not path or not exists(path) then return nil end
  local okL, lib = pcall(ffi.load, path)
  if not okL then return nil end
  local okV, v = pcall(function() return lib.ds_version() end)
  if not okV or v ~= VERSION then return nil end
  local names = { "ds_layer", "ds_voice", "ds_mon", "ds_fx", "ds_unit", "ds_eng" }
  for i, n in ipairs(names) do
    if lib.ds_sizes(i) ~= ffi.sizeof(n) then return nil end
  end
  return lib
end

local name = libName()
if not name then return nil end
local lib, path
for _, p in ipairs(candidates(name)) do
  lib = try(p)
  if lib then path = p break end
end
if not lib then
  local p = extracted(name)
  lib = try(p)
  if lib then path = p end
end
if not lib then return nil end

lib.ds_seed(os.time() % 100000 / 100000)
return { lib = lib, ffi = ffi, MAXN = lib.ds_maxn(), path = path }
