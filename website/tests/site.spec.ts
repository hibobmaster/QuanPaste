import { test, expect, type Page } from "@playwright/test";
import { createCanvas, loadImage } from "@napi-rs/canvas";

async function drawOnCanvas(
  page: Page,
  x: number,
  y: number,
  r: number,
  b: number,
) {
  await page.locator("#specimen").scrollIntoViewIfNeeded();
  const rect = (await page.locator("#specimen").boundingBox())!;
  const move = (a: number, bCoord: number) =>
    page.mouse.move(
      rect.x + (a * rect.width) / 1200,
      rect.y + (bCoord * rect.height) / 760,
    );
  await move(x, y);
  await page.mouse.down();
  await move(r, b);
  await page.mouse.up();
}

async function pixelAt(page: Page, x: number, y: number) {
  return page
    .locator("#specimen")
    .evaluate(
      (canvas: HTMLCanvasElement, [px, py]) =>
        Array.from(canvas.getContext("2d")!.getImageData(px, py, 1, 1).data),
      [x, y],
    );
}

test("workbench: snap, crop, annotate, numbered badge, auto-redact, undo, export PNG, pin and reset", async ({
  page,
}) => {
  await page.goto("/zh-Hans/");
  await page.waitForSelector(".desk.ready");

  const tool = (n: number) => page.locator("[data-tool]").nth(n);

  // Initial selection is the rounded macOS window (1088 × 676)
  await expect(page.locator("#dims")).toHaveText("1088 × 676");

  // Snap to Credentials card and back to Window
  await page.locator('[data-snap="2"]').click();
  await expect(page.locator("#dims")).toHaveText("524 × 458");
  await tool(6).click(); // Undo
  await expect(page.locator("#dims")).toHaveText("1088 × 676");

  // Keyboard crop adjustment via #try focusing .se handle
  await page.locator("#try").click();
  await page.keyboard.press("ArrowLeft");
  await expect(page.locator("#dims")).toHaveText("1078 × 676");

  // Rectangle annotation (tool 1)
  await tool(1).click();
  await drawOnCanvas(page, 680, 210, 1020, 390);

  // Arrow annotation (tool 2)
  await tool(2).click();
  await drawOnCanvas(page, 640, 320, 560, 320);

  // Numbered badge (tool 3)
  await tool(3).click();
  await drawOnCanvas(page, 720, 260, 720, 260);

  // Solid black redaction (tool 4) over Email field
  const beforeMask = await pixelAt(page, 236, 304);
  await tool(4).click();
  await drawOnCanvas(page, 230, 298, 576, 342);
  expect(await pixelAt(page, 236, 304)).toEqual([0, 0, 0, 255]);

  // Undo restores original pixels
  await tool(6).click();
  expect(await pixelAt(page, 236, 304)).toEqual(beforeMask);

  // Auto-detect sensitive info (tool 5) -> Redact all
  await tool(5).click();
  await expect(page.locator("#redact-all")).toBeVisible();
  await page.locator("#redact-all").click();
  expect(await pixelAt(page, 260, 320)).toEqual([0, 0, 0, 255]);
  expect(await pixelAt(page, 260, 460)).toEqual([0, 0, 0, 255]);

  // Export cropped PNG and verify exact dimensions + solid black redacted pixel
  const dlPromise = page.waitForEvent("download");
  await tool(8).click();
  const dl = await dlPromise;
  const img = await loadImage(await dl.path());
  expect([img.width, img.height]).toEqual([1078, 676]);
  const c = createCanvas(1078, 676).getContext("2d");
  c.drawImage(img, 0, 0);
  // Window starts at x=56, y=42, so canvas (260, 320) -> cropped (204, 278)
  const exportedPixel = Array.from(c.getImageData(204, 278, 1, 1).data);
  expect(exportedPixel).toEqual([0, 0, 0, 255]);

  // Spawn floating Pin window from canvas (tool 7)
  await tool(7).click();
  const pin = page.locator(".pin-win").first();
  await expect(pin).toBeVisible();
  await expect(page.locator("#pin-count")).toHaveText("1");

  // Pin stays in viewport after scrolling down
  await page.locator("#reference").scrollIntoViewIfNeeded();
  await expect(pin).toBeInViewport();

  // Move pin via keyboard arrow on drag bar
  const beforePos = await pin.boundingBox();
  await pin.locator(".pin-move").press("ArrowLeft");
  expect((await pin.boundingBox())!.x).toBeLessThan(beforePos!.x);

  // Collapse, toggle hide all via menu bar, and close
  await pin.locator(".pin-min").click();
  await expect(pin.locator(".pin-body")).toBeHidden();
  await page.locator("#mb-pins").click();
  await expect(page.locator("#pin-layer")).toBeHidden();
  await page.locator("#mb-pins").click();
  await expect(page.locator("#pin-layer")).toBeVisible();
  await pin.locator(".pin-close").click();
  await expect(page.locator("#pin-count")).toHaveText("0");

  // Reset restores original selection
  await tool(9).click();
  await expect(page.locator("#dims")).toHaveText("1088 × 676");
});

test("edits cannot affect pixels outside the active selection", async ({
  page,
}) => {
  await page.goto("/en/");
  await page.waitForSelector(".desk.ready");

  // Snap to left Credentials card (96, 146 -> 620, 604)
  await page.locator('[data-snap="2"]').click();
  const outsideBefore = await pixelAt(page, 800, 300);

  await page.locator('[data-tool="4"]').click();
  await drawOnCanvas(page, 240, 280, 900, 420);

  // Inside selection is solid black, outside selection is untouched
  expect(await pixelAt(page, 300, 350)).toEqual([0, 0, 0, 255]);
  expect(await pixelAt(page, 800, 300)).toEqual(outsideBefore);
});

test("specimens: scroll-stitch lab, redaction compare, code/swatch pins, FTS5 search, contact sheet & tabs", async ({
  page,
}) => {
  await page.goto("/");
  await expect(page).toHaveURL(/zh-Hans\/$/);

  // Language switcher & persistence
  await page.locator(".lang summary").click();
  await page.locator('[data-lang="zh-Hant"]').click();
  await expect(page).toHaveURL(/zh-Hant\/$/);
  await page.goto("/");
  await expect(page).toHaveURL(/zh-Hant\/$/);

  // Plate 01: Scroll-stitch auto-scroll + undo + reset
  await expect(page.locator("#stitch-px")).toHaveText("560 px");
  await page.locator("#scroll-auto").click();
  await expect(page.locator("#stitch-px")).not.toHaveText("560 px");
  await page.locator("#scroll-auto").click(); // Pause
  await page.locator("#scroll-undo").click();
  await page.locator("#scroll-reset").click();
  await expect(page.locator("#stitch-px")).toHaveText("560 px");

  // Plate 02: Redaction compare slider & category pills
  await page.locator("#cmp-slider").press("End");
  await expect(page.locator("#cmp-slider")).toHaveValue("100");
  await page.locator('[data-cat="3"]').click();
  await expect(page.locator('[data-cat="3"]')).toHaveAttribute(
    "aria-pressed",
    "false",
  );

  // Plate 03: Pin code snippet & pin color swatch
  await page.locator("#pin-code-btn").click();
  await expect(page.locator(".pin-code pre")).toBeVisible();
  await page.locator(".deck-swatch").first().click();
  await expect(page.locator(".pin-swatch")).toBeVisible();
  await expect(page.locator("#pin-count")).toHaveText("2");

  // Menu bar Eyedropper popover
  await page.locator("#mb-color").click();
  await expect(page.locator("#color-popover")).toBeVisible();
  await page.locator('[data-fmt="rgb"]').click();
  await expect(page.locator("#color-value")).toContainText("rgb(");
  await page.locator("#color-close").click();
  await expect(page.locator("#color-popover")).toBeHidden();

  // Plate 04: History FTS5 search with highlighting
  const search = page.locator("#history-input");
  await search.fill("FrameStyle");
  await expect(page.locator(".hist-row:visible")).toHaveCount(1);
  await expect(page.locator(".hist-row:visible mark")).toHaveCount(1);
  await search.fill("not-in-history-xyz");
  await expect(page.locator("#hist-empty")).toBeVisible();

  // Plate 05: Real macOS Contact Sheet Lightbox
  for (const card of await page.locator(".proof-card").all()) {
    await card.click();
    await page.waitForFunction(
      () =>
        document.querySelector("#lightbox img")!.getBoundingClientRect().width >
        100,
    );
    await page.keyboard.press("Escape");
  }

  // Plate 06: Reference tabs
  await page.locator("#tab-editor").click();
  await expect(page.locator("#panel-editor")).toBeVisible();
  await expect(page.locator("#panel-global")).toBeHidden();

  // English pages contain no stray CJK outside the language switcher menu
  for (const path of ["/en/", "/en/privacy.html", "/en/terms.html"]) {
    await page.goto(path);
    const strayCjk = await page.evaluate(() => {
      const clone = document.body.cloneNode(true) as HTMLElement;
      clone.querySelectorAll(".lang-pop").forEach((el) => el.remove());
      return (clone.textContent || "").match(/[\u4e00-\u9fff]+/g) || [];
    });
    expect(strayCjk).toEqual([]);
  }
});

test.describe("touch, dark mode and responsive layout", () => {
  test.use({ hasTouch: true, colorScheme: "dark" });

  test("all localized pages render cleanly without horizontal overflow across 4 widths", async ({
    page,
  }) => {
    for (const width of [375, 768, 1440, 1920]) {
      await page.setViewportSize({ width, height: 900 });
      for (const l of ["en", "zh-Hans", "zh-Hant"]) {
        await page.goto("/" + l + "/");
        await page.waitForSelector(".desk.ready");

        const scrollW = await page.evaluate(
          () => document.documentElement.scrollWidth,
        );
        expect(scrollW).toBeLessThanOrEqual(width + 1);

        const iconSrc = await page
          .locator(".brand img")
          .first()
          .evaluate((el: HTMLImageElement) => el.currentSrc);
        expect(iconSrc).toContain("icon-dark");

        await page.locator('[data-tool="1"]').tap();
        await expect(page.locator('[data-tool="1"]')).toHaveAttribute(
          "aria-pressed",
          "true",
        );
      }
    }
  });
});

test("footer links to localized static legal pages and language menu preserves document", async ({
  page,
}) => {
  for (const l of ["en", "zh-Hans", "zh-Hant"]) {
    await page.goto("/" + l + "/");
    await expect(page.locator("header a.mb-dl")).toHaveAttribute(
      "href",
      /\.dmg$/,
    );
    await expect(
      page.locator('footer a[href="https://github.com/hibobmaster/QuanPaste"]'),
    ).toHaveCount(1);

    await page.locator('footer a[href$="privacy.html"]').click();
    await expect(page.locator("html")).toHaveAttribute("lang", l);
    await expect(page.locator("main")).toContainText("100");

    await page.locator('footer a[href$="terms.html"]').click();
    await expect(page.locator("html")).toHaveAttribute("lang", l);
    await expect(page.locator("main")).toContainText("MIT");
  }

  for (const [doc, width] of [
    ["privacy", 375],
    ["terms", 1440],
  ] as const) {
    await page.setViewportSize({ width, height: 850 });
    await page.goto("/zh-Hans/" + doc + ".html");
    const menu = page.locator(".lang summary");
    const english = page.locator('[data-lang="en"]');
    await expect(menu).toContainText("简中");
    await expect(english).toBeHidden();
    await menu.click();
    await expect(english).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(english).toBeHidden();
    await menu.click();
    await english.click();
    await expect(page).toHaveURL(new RegExp("/en/" + doc + "\\.html$"));
    await expect(menu).toContainText("EN");
    await page.goto("/");
    await expect(page).toHaveURL(/\/en\/$/);
  }
});
