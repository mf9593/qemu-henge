#!/bin/sh
# apply.sh [--force] —— 从 qemu/（-> ../qemu 上游子模块）+ patches/ 生成 work/src
#
# 为什么不在 qemu/ 里原地打补丁：
#   qemu/ 是**干净的上游检出**，它的 HEAD 必须始终是钉住的 v11.1.3；原地打补丁
#   会让它永久变脏，`git submodule update` 一次就把改动冲掉。work/src 是可丢弃
#   的派生树，apply.sh 幂等重建；patch 序列的哈希存在 work/.patch-hash，
#   没变就跳过（增量编译不会因为重新 cp 而全量重编，cp -a 保留 mtime）。
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$HERE/qemu
WORK=$HERE/work/src
PIN=005c61c0ef6f6ae615283440b4bb7be51b2c6ddd   # upstream v11.1.3

# 子模块的 .git 是 gitfile（指向 ../../.git/modules/src/qemu），不是目录；
# 用 git 自己判断，别用 -d 探测。
git -C "$SRC" rev-parse --git-dir >/dev/null 2>&1 || {
    echo "apply: 缺少上游子模块 src/qemu（git submodule update --init src/qemu；qemu/ 是软链接）" >&2
    exit 1
}
rev=$(git -C "$SRC" rev-parse HEAD)
[ "$rev" = "$PIN" ] || {
    echo "apply: qemu/ 在 $rev，不是钉住的 v11.1.3（$PIN）" >&2
    exit 1
}

HASH=$(cat "$HERE"/patches/*.patch | sha256sum | cut -c1-16)
if [ "${1:-}" != "--force" ] && [ -d "$WORK" ] && [ -f "$HERE/work/.patch-hash" ] &&
   [ "$(cat "$HERE/work/.patch-hash")" = "$HASH" ] &&
   grep -q '_qemu_setjmp' "$WORK/util/coroutine-ucontext.c" 2>/dev/null; then
    echo "apply: patches 未变（$HASH），复用 work/src"
    exit 0
fi

# 关键：$HERE/qemu 是软链接（-> ../qemu），cp -a 会把**软链接本身**拷成 work/src，
# 下一行 rm -rf work/src/.git 就会顺着软链接删掉上游子模块的 .git（真踩过）。
# 所以先 readlink -f 解析，再按“目录内容”拷贝。
REAL=$(readlink -f "$SRC")
rm -rf "$WORK"
mkdir -p "$WORK"
cp -a "$REAL/." "$WORK/"
rm -rf "$WORK/.git"

# 0001..0003 打在 qemu 根；0004 打在 subprojects/slirp 里（它的路径前缀
# 是 a/src/slirp.c，相对 slirp 子项目根，不是 qemu 根）。
cd "$WORK"
# 0001/0002 exist only in the private tree; 0004 is applied inside the slirp
# subproject below (its paths are relative to that root), so skip it here.
for p in "$HERE"/patches/000[0-9]-*.patch; do
    case "$(basename "$p")" in 0004-*) continue ;; esac
    echo "apply: $(basename "$p")"
    patch -p1 --batch --forward < "$p" >/dev/null || {
        echo "apply: FAILED $(basename "$p")" >&2
        exit 1
    }
done
echo "apply: 0004-libslirp-dns-env.patch（在 subprojects/slirp）"
(cd "$WORK/subprojects/slirp" && patch -p1 --batch --forward < "$HERE/patches/0004-libslirp-dns-env.patch" >/dev/null) || {
    echo "apply: FAILED 0004-libslirp-dns-env.patch" >&2
    exit 1
}

# --- PAC-free coroutine setjmp/longjmp（Bionic 的 sigsetjmp 用 PAC 签名，QEMU 协程
# 跨线程/跨栈 siglongjmp 时 PAC AUTH 失败 -> SIGILL ILL_ILLOPN，见 ARMv9.2/PAC 设备）。
# 复刻 Qodroid 2.0.2 Dockerfile：手写裸 setjmp/longjmp（无 PAC/无 sigmask），编进
# 链接已引用的 libqemujmp.a，并把 coroutine-ucontext.c 切到它。apply.sh 还原源码树时
# 不再丢这套 patch。
cat > "$WORK/util/qemu_jmp.h" <<'PODROID_JMP_H'
#ifndef PODROID_QEMU_JMP_H
#define PODROID_QEMU_JMP_H
#include <setjmp.h>
extern int _qemu_setjmp(sigjmp_buf);
__attribute__((noreturn)) extern void _qemu_longjmp(sigjmp_buf, int);
#endif
PODROID_JMP_H
cat > "$WORK/util/qemu_jmp.S" <<'PODROID_JMP_S'
.text
.global _qemu_setjmp
.type _qemu_setjmp,%function
_qemu_setjmp:
stp x19,x20,[x0,#0]
stp x21,x22,[x0,#16]
stp x23,x24,[x0,#32]
stp x25,x26,[x0,#48]
stp x27,x28,[x0,#64]
stp x29,x30,[x0,#80]
mov x9,sp
str x9,[x0,#96]
stp d8,d9,[x0,#104]
stp d10,d11,[x0,#120]
stp d12,d13,[x0,#136]
stp d14,d15,[x0,#152]
mov w0,#0
ret
.size _qemu_setjmp,.-_qemu_setjmp
.global _qemu_longjmp
.type _qemu_longjmp,%function
_qemu_longjmp:
ldp x19,x20,[x0,#0]
ldp x21,x22,[x0,#16]
ldp x23,x24,[x0,#32]
ldp x25,x26,[x0,#48]
ldp x27,x28,[x0,#64]
ldp x29,x30,[x0,#80]
ldr x9,[x0,#96]
mov sp,x9
ldp d8,d9,[x0,#104]
ldp d10,d11,[x0,#120]
ldp d12,d13,[x0,#136]
ldp d14,d15,[x0,#152]
cmp w1,#0
csinc w0,w1,wzr,ne
br x30
.size _qemu_longjmp,.-_qemu_longjmp
.section .note.GNU-stack,"",%progbits
PODROID_JMP_S
sed -i '1i#include "qemu_jmp.h"' "$WORK/util/coroutine-ucontext.c"
sed -i 's/\bsigsetjmp(\([^,]*\), *0)/_qemu_setjmp(\1)/g' "$WORK/util/coroutine-ucontext.c"
sed -i 's/\bsiglongjmp(/_qemu_longjmp(/g' "$WORK/util/coroutine-ucontext.c"
# 编 shim 进链接已引用的 /tmp/qemu-deps/lib/libqemujmp.a（原来是空壳）。
NDKBIN=/root/buildenv/ndk/android-ndk-r27d/toolchains/llvm/prebuilt/linux-aarch64/bin
CC_SHIM=${CC_SHIM:-$NDKBIN/aarch64-linux-android26-clang}
AR_SHIM=${AR_SHIM:-$NDKBIN/llvm-ar}
SYSROOT_SHIM=${SYSROOT_SHIM:-/root/buildenv/ndk/android-ndk-r27d/toolchains/llvm/prebuilt/linux-aarch64/sysroot}
if [ -x "$CC_SHIM" ]; then
    "$CC_SHIM" --sysroot="$SYSROOT_SHIM" -target aarch64-linux-android26 -c "$WORK/util/qemu_jmp.S" -o /tmp/qemu_jmp.o && \
    mkdir -p /tmp/qemu-deps/lib && \
    "$AR_SHIM" rcs /tmp/qemu-deps/lib/libqemujmp.a /tmp/qemu_jmp.o && \
    echo "apply: PAC-free jmp shim → /tmp/qemu-deps/lib/libqemujmp.a"
else
    echo "apply: WARN 找不到 NDK clang，未能编 jmp shim（PAC 设备上 9p 会 SIGILL）" >&2
fi

printf '%s\n' "$HASH" > "$HERE/work/.patch-hash"
echo "apply: work/src 就绪（patch series $HASH）"
