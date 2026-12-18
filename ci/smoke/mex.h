// Minimal stand-in for MATLAB's mex.h, used only to compile and smoke-test
// neuron_api.cpp outside MATLAB. Not MathWorks code.
#pragma once
#include <cstddef>
#include <cstdint>
typedef size_t mwSize;
typedef size_t mwIndex;
typedef struct mxArray_tag mxArray;
typedef enum { mxUNKNOWN_CLASS, mxCHAR_CLASS, mxDOUBLE_CLASS, mxUINT64_CLASS, mxLOGICAL_CLASS } mxClassID;
typedef enum { mxREAL, mxCOMPLEX } mxComplexity;
extern "C" {
double mxGetScalar(const mxArray*);
void mexErrMsgIdAndTxt(const char*, const char*, ...);
void* mxGetData(const mxArray*);
double* mxGetPr(const mxArray*);
mxArray* mxCreateNumericMatrix(mwSize, mwSize, mxClassID, mxComplexity);
mxArray* mxCreateDoubleScalar(double);
mxArray* mxCreateDoubleMatrix(mwSize, mwSize, mxComplexity);
mxArray* mxCreateLogicalScalar(bool);
mxArray* mxCreateString(const char*);
size_t mxGetNumberOfElements(const mxArray*);
bool mxIsUint64(const mxArray*);
bool mxIsClass(const mxArray*, const char*);
mxClassID mxGetClassID(const mxArray*);
int mxGetString(const mxArray*, char*, mwSize);
int mexPrintf(const char*, ...);
int mexEvalString(const char*);
int mexCallMATLAB(int, mxArray**, int, mxArray**, const char*);
void mexFunction(int, mxArray*[], int, const mxArray*[]);
}
