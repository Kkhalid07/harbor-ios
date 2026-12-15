#!/usr/bin/env bash
# Run from Xcode's app target, once per platform/architecture. Never start a swarm here.
set -euo pipefail
cd "$SRCROOT"
sdk="$PLATFORM_NAME"
case "$sdk" in
  iphoneos) archs=arm64 ;;
  iphonesimulator) archs="${ARCHS:-$(uname -m)}" ;;
  *) exit 2 ;;
esac
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
cache="$HOME/.cache/harbor/p2p"
key="$( (xcodebuild -version; xcrun --sdk "$sdk" --show-sdk-version; cat scripts/build-p2p.sh Native/P2P/*) | shasum -a 256 | cut -d' ' -f1)"
mkdir -p "$cache/sources" "$SRCROOT/build/P2P/$sdk"
checked_git() {
  local url="$1" tag="$2" commit="$3" dest="$4"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" "$url" "$dest"
  test "$(git -C "$dest" rev-parse HEAD)" = "$commit"
}
download() {
  if ! (cd "$cache/sources" && echo "$2  $3" | shasum -a 256 -c - >/dev/null 2>&1); then
    curl --fail --location --proto '=https' --retry 3 -o "$cache/sources/$3" "$1"
  fi
  (cd "$cache/sources" && echo "$2  $3" | shasum -a 256 -c -)
}
build_arch() {
  local arch="$1" ssl_target min product work native jobs
  case "$sdk:$arch" in
    iphoneos:arm64) ssl_target=ios64-xcrun; min=-miphoneos-version-min=16.0 ;;
    iphonesimulator:arm64) ssl_target=iossimulator-arm64-xcrun; min=-mios-simulator-version-min=16.0 ;;
    iphonesimulator:x86_64) ssl_target=iossimulator-x86_64-xcrun; min=-mios-simulator-version-min=16.0 ;;
    *) echo "Unsupported architecture $arch for $sdk" >&2; exit 2 ;;
  esac
  product="$cache/$key/$sdk-$arch"
  if test -d "$product" && (cd "$product" && test -s checksums && shasum -a 256 -c checksums >/dev/null 2>&1); then return 0; fi
  mkdir -p "$product"
  work="$(mktemp -d "${TEMP_DIR:-${TMPDIR:-/tmp}}/harbor-p2p.XXXXXXXX")"
  native="$SRCROOT/Native/P2P"
  cd "$work"
  unset ARCHS SDKROOT CFLAGS CXXFLAGS LDFLAGS CPPFLAGS CC CXX LD AR MAKEFLAGS PLATFORM_NAME
  export IPHONEOS_DEPLOYMENT_TARGET=16.0
  checked_git https://github.com/arvidn/libtorrent.git v2.0.16 0a49da5d07a961b8f3e423a3a2ca83517ad8b37d lt
  git -C lt submodule update --init --depth 1 deps/try_signal
  test "$(git -C lt/deps/try_signal rev-parse HEAD)" = 105cce59972f925a33aa6b1c3109e4cd3caf583d
  checked_git https://github.com/openssl/openssl.git openssl-3.5.9 45e844fa2a14ec92d146bd8f5778ac130b6625fb openssl
  download https://archives.boost.io/release/1.87.0/source/boost_1_87_0.tar.bz2 \
    af57be25cb4c4f4b413ed692fe378affb4352ea50fbe294a11ef548f4d527d89 boost_1_87_0.tar.bz2
  tar xjf "$cache/sources/boost_1_87_0.tar.bz2" boost_1_87_0/boost boost_1_87_0/LICENSE_1_0.txt
  download https://files.pythonhosted.org/packages/9a/3c/c17fb3ca2d9c3acff52e30b309f538586f9f5b9c9cf454f3845fc9af4881/certifi-2026.2.25-py3-none-any.whl \
    027692e4402ad994f1c42e52a4997a9763c646b73e4096e4d5d6db8af1d6f0fa certifi.whl
  # OpenSSL has no iOS CA path. Add roots only to this library's outbound TLS context.
  python3 - "$cache/sources/certifi.whl" <<'PY'
import sys, zipfile, pathlib, re
z = zipfile.ZipFile(sys.argv[1])
roots = re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", z.read("certifi/cacert.pem").decode(), re.S)
assert len(roots) > 50
pathlib.Path("certifi.LICENSE").write_bytes(z.read(next(n for n in z.namelist() if n.endswith("/LICENSE"))))
p = pathlib.Path("lt/src/session_impl.cpp")
s = p.read_text()
line = "m_ssl_ctx.set_default_verify_paths(ec);"
assert s.count(line) == 1
table = ",\n".join('R"pem('+pem+'\n)pem"' for pem in roots)
p.write_text(s.replace(line, 'static char const* const harbor_roots[] = {' + table +
    '};\nfor (auto cert : harbor_roots) m_ssl_ctx.add_certificate_authority(boost::asio::buffer(std::string(cert)), ec);'))
PY
  jobs="$(sysctl -n hw.ncpu)"
  if (( jobs > 4 )); then jobs=4; fi
  (cd openssl && perl Configure "$ssl_target" "$min" no-shared no-tests no-module no-apps no-asm \
     "--prefix=$work/deps" && make -s -j"$jobs" build_libs)
  test -s openssl/libssl.a && test -s openssl/libcrypto.a
  cmake -S "$native" -B obj -G "Unix Makefiles" -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT="$(xcrun --sdk "$sdk" --show-sdk-path)" -DCMAKE_OSX_ARCHITECTURES="$arch" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 -DCMAKE_BUILD_TYPE=Release -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DLT_ROOT="$work/lt" -DBOOST_ROOT="$work/boost_1_87_0" -DBoost_INCLUDE_DIR="$work/boost_1_87_0" \
    -DOPENSSL_INCLUDE_DIR="$work/openssl/include" -DOPENSSL_SSL_LIBRARY="$work/openssl/libssl.a" \
    -DOPENSSL_CRYPTO_LIBRARY="$work/openssl/libcrypto.a"
  cmake --build obj --parallel "$jobs" --target bridge
  xcrun libtool -static -o "$product/libHarborP2P.a" obj/out/*.a openssl/libssl.a openssl/libcrypto.a
  (echo 'Harbor P2P: libtorrent 2.0.16 (bundled TLS roots), try_signal, Boost 1.87, OpenSSL 3.5.9, certifi 2026.2.25'
   echo 'CA source (MPL 2.0): https://pypi.org/project/certifi/2026.2.25/'
   cat lt/LICENSE lt/deps/try_signal/LICENSE* boost_1_87_0/LICENSE_1_0.txt openssl/LICENSE.txt certifi.LICENSE) > "$product/P2PNotices.txt"
  (cd "$product" && shasum -a 256 libHarborP2P.a P2PNotices.txt > checksums)
  cd "$SRCROOT"
}
architectures=()
libs=()
for arch in $archs; do
  build_arch "$arch"
  product="$cache/$key/$sdk-$arch"
  xcrun lipo -verify_arch "$arch" "$product/libHarborP2P.a"
  architectures+=("$arch")
  libs+=("$product/libHarborP2P.a")
done
if (( ${#architectures[@]} == 0 )); then exit 2; fi
out="$SRCROOT/build/P2P/$sdk/libHarborP2P.a"
if (( ${#libs[@]} == 1 )); then
  cp "${libs[0]}" "$out"
else
  xcrun lipo -create "${libs[@]}" -output "$out"
fi
mkdir -p "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
cp "$cache/$key/$sdk-${architectures[0]}/P2PNotices.txt" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/"
du -h "$out"
