#import <Foundation/Foundation.h>
#import "openpane_ffi.h"

#ifdef __cplusplus
extern "C" {
#endif

bool op_ios_runtime_available(void);
void op_lock_engine(void);
void op_unlock_engine(void);

#ifdef __cplusplus
}
#endif
