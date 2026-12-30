{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "switchblade";
  version = "0.1.6";

  src = fetchurl {
    url = "https://github.com/anomalyco/switchblade/releases/download/v${finalAttrs.version}/Switchblade-${finalAttrs.version}-macos-arm64.zip";
    hash = "sha256-V4B+A9thKBtZSuY1KecAkpEsXA6iKKx16uljN6cjUz8=";
  };

  nativeBuildInputs = [ unzip ];
  sourceRoot = ".";
  # Preserve the upstream app signature.
  dontFixup = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/Applications" "$out/bin"
    cp -R Switchblade.app "$out/Applications/"
    ln -s ../Applications/Switchblade.app/Contents/MacOS/switchblade "$out/bin/switchblade"

    runHook postInstall
  '';

  meta = {
    description = "Desktop launcher for apps, files and clipboard history";
    homepage = "https://anoma.ly/switchblade/";
    license = lib.licenses.mit;
    mainProgram = "switchblade";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
