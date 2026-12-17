# QuanPaste website

The QuanPaste website is a static site built with Vite and TypeScript. It includes an interactive macOS capture workbench, live scroll-stitch/redaction/pin/FTS5 specimens, and separate pages for English, Simplified Chinese, and Traditional Chinese.

## Local development

Use Node.js 24 and npm. Start in the QuanPaste repository root.

```sh
cd website
npm ci
npm run dev
```

Open the local URL printed by Vite. On startup, Vite copies the app icons and demos from `../docs/assets/` and the Lucide license into `public/app/`. Git ignores this generated directory.

The site root redirects visitors to their saved language or the first supported language in their browser preferences. English is the fallback. To open a specific language directly, visit `/en/`, `/zh-Hans/`, or `/zh-Hant/`.

The site saves the language preference in `localStorage`. Screenshots and pins stay in memory until the page reloads.

## Build and test

Install Google Chrome locally. From the `website/` directory, run the following commands to build the site, install Playwright WebKit, and run the browser tests.

```sh
npm run build
npx playwright install webkit
npm test
```

Playwright starts a preview server on port 4193 and tests the production build in Chrome and WebKit. Rebuild after making changes so the tests cover the latest code.

Run `npm run preview` to inspect the build over HTTP. To check keyboard controls, press Tab to focus a selection handle or the move button on a pin. Arrow keys move it by 10 pixels. Hold Shift for 1-pixel adjustments.

## Deploy

The [website workflow](../.github/workflows/website.yml) deploys `website/dist/` to Cloudflare Pages on pushes to `main` that change the site, PNG or GIF files in `docs/assets/`, or the workflow itself. Changes limited to the website README, browser tests, or Playwright configuration skip deployment.

Set the Pages production branch to `main`. In GitHub Actions repository settings, set the secrets `CLOUDFLARE_API_TOKEN` (Cloudflare Pages Edit) and `CLOUDFLARE_ACCOUNT_ID`, and the variable `CLOUDFLARE_PROJECT_NAME` to the Pages project name.

After the [Release workflow](../.github/workflows/release.yml) succeeds, the website workflow automatically rebuilds from `main`. All three languages use the same verified download links. Failed or cancelled releases skip deployment. To retry a deployment, open **Actions → Deploy website to Cloudflare Pages → Run workflow** and select `main`.

### Other static hosts

Copy the contents of `dist/` to a static host that serves `index.html` for directory requests. The site works at the domain root or under a subpath. Preserve the language directories and their capitalization.

The built site runs independently of the repository. It requires no SPA rewrites, backend services, or runtime environment variables.

## Maintenance

- **Downloads.** At build time, `src/release.ts` checks the latest stable GitHub release. It uses the release only if the version tag and download URLs for both the standard arm64 DMG and its SHA-256 checksum match the expected format. Local development uses the verified v1.0.0 release. Standalone builds fall back to that version if the request fails or the assets are unavailable. The Pages workflow uses the read-only GitHub token to fetch release metadata before building. Deployment stops if the lookup fails or the standard DMG or checksum is missing.
- **Content & localization.** Translations live per language in `src/locales/` (`en.ts`, `zh-Hans.ts`, `zh-Hant.ts`) behind a shared TypeScript schema (`src/locales/schema.ts`) and central registry (`src/locales/index.ts`). `vite.config.ts` generates localized `/<lang>/`, `/<lang>/privacy.html`, and `/<lang>/terms.html` routes virtually in dev and emits static HTML files into `dist/<lang>/` on build—so adding a new language requires only adding a file under `src/locales/` and registering it in `src/locales/index.ts`. Download links point to the project's GitHub releases. The site serves its own demo assets and loads no third-party scripts, analytics, or fonts.
- **Capture workbench.** `src/workbench.ts` renders a 1200 × 760 macOS specimen window with native rounded corners. Visitors can snap to detected window subviews (`Tab`), crop via handles or keyboard arrows, draw rectangles, arrows, numbered badges, or solid black masks, run auto-detect sensitive info (`Y`) with `Tab` review, spawn draggable/zoomable/opacity-adjustable desktop pins, and export cropped PNGs. All specimens use fictional sample data and never capture the visitor's screen or transmit data.


## Privacy and terms

Each locale has standalone `privacy.html` and `terms.html` pages that work without JavaScript. Edit the text in each language file under `src/locales/` (`legalCopy`). Before distribution, review the contact channel, data handling, hosting practices and update date against the shipping version. Use the public HTTPS URL of the deployed policy in App Store Connect and in the app. These website terms do not configure a custom App Store EULA.
