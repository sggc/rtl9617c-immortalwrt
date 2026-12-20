#!/usr/bin/env bash
#
# 计算工具链指纹，用于复用已编译的交叉工具链缓存。
#
# 指纹只由「决定工具链形态」的因素构成：
#   GCC_VERSION / BINUTILS_VERSION / LIBC（来自 .config）
#   toolchain/build_version（上游的工具链构建版本号）
#   toolchain/ 目录内容哈希（任何 patch、Makefile 改动都会改变它）
#
# 刻意不含机型、包列表、主机名：换设备或改包列表时工具链完全相同，
# 继续复用同一份缓存。
#
# 用法：toolchain-fingerprint.sh <源码根目录>
# 输出：stdout 打印明细；若设置了 $GITHUB_OUTPUT，额外写入 fingerprint=。
#
set -euo pipefail

TOPDIR="${1:-.}"
if [ ! -d "$TOPDIR" ]; then
	echo "::error::源码目录不存在: $TOPDIR" >&2
	exit 1
fi
cd "$TOPDIR"

if [ ! -f .config ]; then
	echo "::error::$TOPDIR/.config 不存在（需先执行 make defconfig）" >&2
	exit 1
fi

cfg() {
	grep -E "^CONFIG_$1=" .config | head -1 | cut -d'"' -f2
}

GCCV=$(cfg GCC_VERSION)
BINV=$(cfg BINUTILS_VERSION)
LIBC=$(cfg LIBC)

# 三个决定性参数缺一不可；缺了就立即失败，避免退化成残缺指纹去命中错误缓存。
for pair in "GCC_VERSION=$GCCV" "BINUTILS_VERSION=$BINV" "LIBC=$LIBC"; do
	if [ -z "${pair#*=}" ]; then
		echo "::error::${pair%%=*} 为空，.config 可能未生成完整" >&2
		exit 1
	fi
done

# build_version 变化等于上游宣布所有已编译工具链作废；只取首行防脏数据。
BUILDER=$(head -1 toolchain/build_version 2>/dev/null | tr -d '[:space:]')
BUILDER=${BUILDER:-0}

if [ ! -d toolchain ]; then
	echo "::error::$TOPDIR/toolchain 目录不存在" >&2
	exit 1
fi

# 与上游 toolchain/Makefile 的 toolchain_hash 同思路：逐文件内容 md5 → 排序 → 再 md5。
TREE=$(find toolchain -type f ! -path '*/.*' \
	! -name '*.orig' ! -name '*.rej' ! -name '*~' \
	-exec md5sum {} + | awk '{print $1}' | LC_ALL=C sort | md5sum | cut -c1-16)

if [ -z "$TREE" ]; then
	echo "::error::toolchain/ 内容哈希计算失败" >&2
	exit 1
fi

FPRINT="${GCCV}-${BINV}-${LIBC}-${BUILDER}-${TREE}"

echo "gcc=${GCCV} binutils=${BINV} libc=${LIBC} build_version=${BUILDER}"
echo "toolchain 内容哈希=${TREE}"
echo "指纹=${FPRINT}"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
	echo "fingerprint=${FPRINT}" >>"$GITHUB_OUTPUT"
fi
