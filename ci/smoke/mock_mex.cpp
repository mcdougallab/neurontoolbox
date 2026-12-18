// Tiny mock of the MATLAB mx/mex runtime, enough to drive neuron_api's
// loader and nrn_hoc_call / nrn_get_value outside MATLAB.
#include "mex.h"
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
struct mxArray_tag { mxClassID cls; std::string s; double d[1]; uint64_t u[1]; };
extern "C" {
double mxGetScalar(const mxArray* a) { return a->cls == mxUINT64_CLASS ? (double)a->u[0] : a->d[0]; }
void mexErrMsgIdAndTxt(const char* id, const char* fmt, ...) {
  va_list ap; va_start(ap, fmt); fprintf(stderr, "MEX ERROR %s: ", id); vfprintf(stderr, fmt, ap); va_end(ap);
  fprintf(stderr, "\n"); exit(2);
}
void* mxGetData(const mxArray* a) { return a->cls == mxUINT64_CLASS ? (void*)a->u : (void*)a->d; }
double* mxGetPr(const mxArray* a) { return (double*)a->d; }
mxArray* mxCreateNumericMatrix(mwSize, mwSize, mxClassID c, mxComplexity) { auto a = new mxArray_tag(); a->cls = c; return a; }
mxArray* mxCreateDoubleScalar(double v) { auto a = new mxArray_tag(); a->cls = mxDOUBLE_CLASS; a->d[0] = v; return a; }
mxArray* mxCreateDoubleMatrix(mwSize, mwSize, mxComplexity) { return mxCreateDoubleScalar(0); }
mxArray* mxCreateLogicalScalar(bool b) { auto a = mxCreateDoubleScalar(b); a->cls = mxLOGICAL_CLASS; return a; }
mxArray* mxCreateString(const char* s) { auto a = new mxArray_tag(); a->cls = mxCHAR_CLASS; a->s = s; return a; }
size_t mxGetNumberOfElements(const mxArray* a) { return a->cls == mxCHAR_CLASS ? a->s.size() : 1; }
bool mxIsUint64(const mxArray* a) { return a->cls == mxUINT64_CLASS; }
bool mxIsClass(const mxArray* a, const char* n) { return !strcmp(n, "char") && a->cls == mxCHAR_CLASS; }
mxClassID mxGetClassID(const mxArray* a) { return a->cls; }
int mxGetString(const mxArray* a, char* buf, mwSize n) { snprintf(buf, n, "%s", a->s.c_str()); return 0; }
int mexPrintf(const char* fmt, ...) { va_list ap; va_start(ap, fmt); int r = vprintf(fmt, ap); va_end(ap); fflush(stdout); return r; }
int mexEvalString(const char*) { return 0; }
int mexCallMATLAB(int, mxArray**, int, mxArray**, const char*) { return 1; }
}
#include <vector>
static void call(std::vector<const char*> args, mxArray** out) {
  std::vector<const mxArray*> in;
  for (auto a : args) in.push_back(mxCreateString(a));
  mexFunction(out ? 1 : 0, out, (int)in.size(), in.data());
}
int main(int argc, char** argv) {
  // Like neuron.launch() with a bundle: pass the paths as arguments. The
  // environment is otherwise empty, so this also checks that the MEX sets
  // NEURONHOME / HOC_LIBRARY_PATH itself.
  const char* nrniv = getenv("SMOKE_LIBNRNIV");
  if (nrniv) call({"load", nrniv, getenv("SMOKE_LIBMODLREG"), getenv("SMOKE_NEURONHOME")}, nullptr);
  // argv[1..]: HOC statements to run in order; then print the value of `peak`.
  for (int i = 1; i < argc; ++i) call({"nrn_hoc_call", argv[i]}, nullptr);
  mxArray* out[1] = { nullptr };
  call({"nrn_get_value", "peak"}, out);
  printf("peak (read back through nrn_get_value) = %.4f\n", mxGetScalar(out[0]));
  return 0;
}
