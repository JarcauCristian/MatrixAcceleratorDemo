#include <stdint.h>
#include "ImtMatrixAccelerator.h"

_Alignas(32) int32_t lhs[64];
_Alignas(32) int32_t rhs[64];
_Alignas(32) int32_t result[64];

int main(void)
{
    for (int i = 0; i < 64; ++i) {
        lhs[i] = 3 * i - 97;
        rhs[i] = 29 - i;
        result[i] = -999;
    }

    MA_DEFINE_int32_t(0, 8, 8);
    MA_DEFINE_int32_t(1, 8, 8);
    MA_DEFINE_int32_t(2, 8, 8);
    MA_LOC_RECT(0, 0, 0);
    MA_LOC_RECT(1, 0, 512);
    MA_LOC_RECT(2, 512, 512);

    asm volatile("fence iorw, iorw" ::: "memory");
    MA_LOAD_REGISTER(0, lhs);
    MA_LOAD_REGISTER(1, rhs);
    MA_VV_ADD(2, 0, 1);
    MA_STORE_REGISTER(2, result);
    asm volatile("fence iorw, iorw" ::: "memory");

    for (int i = 0; i < 64; ++i)
        if (result[i] != 2 * i - 68)
            return i + 1;
    return 0;
}
