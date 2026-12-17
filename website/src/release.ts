export const repo = "https://github.com/hibobmaster/QuanPaste";
export const fallback = "1.0.0";
export async function version(release?: string) {
  try {
    const { tag_name, assets } =
      release !== undefined
        ? JSON.parse(release)
        : await fetch(
            "https://api.github.com/repos/hibobmaster/QuanPaste/releases/latest",
            { signal: AbortSignal.timeout(5000) },
          ).then((res) => res.json());
    if (/^v\d+\.\d+\.\d+$/.test(tag_name)) {
      const v = tag_name.slice(1);
      if (
        ["", ".sha256"].every((ext) =>
          assets.some(
            (a: { browser_download_url: string }) =>
              a.browser_download_url === dmg(v) + ext,
          ),
        )
      )
        return v;
    }
  } catch (error) {
    if (release !== undefined) throw error;
  }
  if (release !== undefined)
    throw new Error("Latest release is missing a stable tag, DMG or checksum.");
  console.warn(
    "Release unavailable or no standard DMG. Using verified v" + fallback,
  );
  return fallback;
}
export const dmg = (v: string) =>
  repo + "/releases/download/v" + v + "/QuanPaste-" + v + "-macos-arm64.dmg";
