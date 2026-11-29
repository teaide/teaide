// Turns a recording (the screencast frames and the story's marks) into the promo's cuts: the intro, the app framed as
// a macOS window, the captions and the outro, joined by ffmpeg.
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const size = { width: 1920, height: 1080 };
const fps = 30;
const fade = 0.25;
const win = { x: 192, y: 50, width: 1536, bar: 30, height: 864, radius: 10 };
const content = { x: win.x, y: win.y + win.bar, width: win.width, height: win.height };

export const assemble = async ({ browser, work, out, recording, build, root, ffmpeg }) => {
  const media = join(work, "media");
  rmSync(media, { recursive: true, force: true });
  mkdirSync(media, { recursive: true });
  const run = (args) => execFileSync(ffmpeg, ["-hide_banner", "-loglevel", "error", "-y", ...args], { stdio: ["ignore", "inherit", "inherit"], maxBuffer: 1 << 26 });
  const encode = ["-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p", "-r", String(fps)];
  const fonts = readdirSync(join(build, "shell/www/fonts"));
  const font = (prefix) => readFileSync(join(build, "shell/www/fonts", fonts.find((name) => name.startsWith(prefix) && name.endsWith(".woff2")))).toString("base64");
  const faces = [
    ["IBM Plex Sans", 300, "IBMPlexSans-Light-"],
    ["IBM Plex Sans", 400, "IBMPlexSans-Regular-"],
    ["IBM Plex Sans", 600, "IBMPlexSans-SemiBold-"],
    ["IBM Plex Mono", 400, "IBMPlexMono-Regular-"],
  ]
    .map(([family, weight, prefix]) => `@font-face { font-family: "${family}"; font-weight: ${weight}; src: url(data:font/woff2;base64,${font(prefix)}) format("woff2"); }`)
    .join("\n");
  const icon = readFileSync(join(root, "packaging/macos/AppIcon.svg"), "utf8").replace(/<\?xml[^>]*>/, "");
  const { marks, frames } = recording;
  const t0 = frames[0].at;
  const first = readFileSync(frames[0].file).toString("base64");
  const r = win.radius;
  const hole = `M0 0H${size.width}V${size.height}H0Z M${content.x} ${content.y}H${content.x + content.width}V${content.y + content.height - r}Q${content.x + content.width} ${content.y + content.height} ${content.x + content.width - r} ${content.y + content.height}H${content.x + r}Q${content.x} ${content.y + content.height} ${content.x} ${content.y + content.height - r}Z`;
  const stage = `<!doctype html><html><head><meta charset="utf-8"><style>
    ${faces}
    html, body { margin: 0; width: ${size.width}px; height: ${size.height}px; overflow: hidden; background: transparent; font-family: "IBM Plex Sans", sans-serif; -webkit-font-smoothing: antialiased; }
    #backdrop { position: absolute; inset: 0; background: radial-gradient(1300px 820px at 50% 38%, #13201f 0%, #0d1112 52%, #08090a 100%); }
    #backdrop.holed { clip-path: path(evenodd, "${hole}"); }
    #shadow { position: absolute; left: ${win.x}px; top: ${win.y}px; width: ${win.width}px; height: ${win.bar + win.height}px; border-radius: ${r}px; box-shadow: 0 34px 90px rgba(0,0,0,.6), 0 8px 24px rgba(0,0,0,.35); }
    #win { position: absolute; left: ${win.x}px; top: ${win.y}px; width: ${win.width}px; height: ${win.bar + win.height}px; border-radius: ${r}px; overflow: hidden; transform-origin: 50% 50%; }
    #win.hollow { overflow: visible; }
    #bar { position: absolute; left: 0; top: 0; right: 0; height: ${win.bar}px; background: #1f1f1f; border-radius: ${r}px ${r}px 0 0; box-shadow: inset 0 -1px 0 #2e2e2e, inset 0 1px 0 rgba(255,255,255,.06); display: flex; align-items: center; justify-content: center; }
    #bar .lights { position: absolute; left: 13px; top: 9px; display: flex; gap: 8px; }
    #bar .lights i { width: 12px; height: 12px; border-radius: 50%; display: block; box-shadow: inset 0 0 0 .5px rgba(0,0,0,.25); }
    #bar .title { color: #a8a8a8; font-size: 13px; font-weight: 600; letter-spacing: .01em; }
    #shot { position: absolute; left: 0; top: ${win.bar}px; width: ${win.width}px; height: ${win.height}px; display: block; }
    #edge { position: absolute; inset: 0; border-radius: ${r}px; box-shadow: inset 0 0 0 1px rgba(255,255,255,.09); pointer-events: none; }
    #icon { position: absolute; left: 50%; top: 50%; width: 300px; height: 300px; margin: -150px 0 0 -150px; }
    #icon svg { width: 100%; height: 100%; display: block; }
    #cursor { position: absolute; left: 0; top: 0; filter: drop-shadow(0 1px 2px rgba(0,0,0,.6)); }
    #line { position: absolute; left: 0; right: 0; top: 640px; text-align: center; color: #f4f4f4; font-size: 46px; font-weight: 300; letter-spacing: -.005em; }
    #version { position: absolute; left: 0; right: 0; top: 724px; text-align: center; color: #8d8d8d; font: 400 22px "IBM Plex Mono", monospace; letter-spacing: .04em; }
    #caption { position: absolute; left: ${win.x}px; top: ${content.y + content.height + 34}px; display: flex; align-items: center; gap: 14px; color: #e0e0e0; font-size: 27px; font-weight: 400; letter-spacing: .005em; }
    #caption::before { content: ""; width: 3px; height: 26px; background: #3ddbd9; border-radius: 2px; }
  </style></head><body>
    <div id="backdrop"></div>
    <div id="shadow"></div>
    <div id="win"><div id="bar"><span class="lights"><i style="background:#ff5f57"></i><i style="background:#febc2e"></i><i style="background:#28c840"></i></span><span class="title">TeaIDE</span></div><img id="shot" src="data:image/jpeg;base64,${first}"><div id="edge"></div></div>
    <div id="icon">${icon}</div>
    <svg id="cursor" width="26" height="34" viewBox="0 0 20 26"><path d="M2 1.5 L2 20.5 L6.6 16.4 L9.8 23.6 L13 22.2 L9.9 15.2 L16.2 15.2 Z" fill="#ffffff" stroke="#161616" stroke-width="1.4" stroke-linejoin="round"/></svg>
    <div id="line"></div><div id="version"></div><div id="caption"></div>
  </body></html>`;
  const page = await browser.newPage({ viewport: size, deviceScaleFactor: 1 });
  await page.setContent(stage);
  await page.evaluate(() => document.fonts.ready);
  const set = (state) =>
    page.evaluate((state) => {
      for (const [id, style] of Object.entries(state.styles ?? {})) Object.assign(document.getElementById(id).style, style);
      for (const [id, text] of Object.entries(state.texts ?? {})) document.getElementById(id).textContent = text;
      for (const [id, names] of Object.entries(state.classes ?? {})) document.getElementById(id).className = names;
    }, state);
  const hidden = { display: "none" };
  const shown = { display: "block" };

  await set({ styles: { win: { ...shown }, shot: hidden, icon: hidden, cursor: hidden, line: hidden, version: hidden, caption: hidden, shadow: shown }, classes: { backdrop: "holed", win: "hollow" } });
  await page.screenshot({ path: join(media, "chrome.png"), omitBackground: true });

  const clamp = (x) => Math.max(0, Math.min(1, x));
  const ease = (x) => 1 - Math.pow(1 - clamp(x), 3);
  const smooth = (x) => {
    const c = clamp(x);
    return c * c * (3 - 2 * c);
  };
  const render = async (name, seconds, frame) => {
    const folder = join(media, name);
    mkdirSync(folder);
    for (let index = 0; index < Math.round(seconds * fps); index++) {
      await set(frame(index / fps));
      await page.screenshot({ path: join(folder, `${String(index).padStart(5, "0")}.jpg`), type: "jpeg", quality: 95 });
    }
    run(["-framerate", String(fps), "-i", join(folder, "%05d.jpg"), ...encode, join(media, `${name}.mp4`)]);
    return seconds;
  };

  const introLength = 2.7;
  await render("intro", introLength, (t) => {
    const press = (at) => (t >= at && t < at + 0.09 ? 0.93 : t >= at + 0.09 && t < at + 0.16 ? 0.93 + (0.07 * (t - at - 0.09)) / 0.07 : 1);
    const scale = Math.min(press(1.15), press(1.33)) * (0.97 + 0.03 * ease(t / 0.5));
    const open = ease((t - 1.6) / 0.75);
    const start = { x: 1330, y: 860 };
    const target = { x: 985, y: 575 };
    const along = smooth((t - 0.35) / 0.7);
    const growth = 0.14 + 0.86 * open;
    const iconCentre = { x: size.width / 2, y: size.height / 2 };
    const winCentre = { x: win.x + win.width / 2, y: win.y + (win.bar + win.height) / 2 };
    const dx = (iconCentre.x - winCentre.x) * (1 - open);
    const dy = (iconCentre.y - winCentre.y) * (1 - open);
    return {
      classes: { backdrop: "", win: "" },
      styles: {
        backdrop: { opacity: String(ease(t / 0.45)) },
        icon: { display: "block", opacity: String(ease(t / 0.45) * (1 - smooth((t - 1.6) / 0.35))), transform: `scale(${scale * (1 - 0.25 * smooth((t - 1.6) / 0.5))})`, filter: `brightness(${scale < 0.99 ? 0.86 : 1})` },
        cursor: { display: "block", opacity: String(smooth((t - 0.25) / 0.3) * (1 - smooth((t - 1.65) / 0.3))), transform: `translate(${start.x + (target.x - start.x) * along}px, ${start.y + (target.y - start.y) * along}px) scale(${scale < 0.99 ? 0.88 : 1})` },
        win: { display: t >= 1.6 ? "block" : "none", opacity: String(smooth((t - 1.6) / 0.3)), transform: `translate(${dx}px, ${dy}px) scale(${growth})` },
        shadow: { display: t >= 1.6 ? "block" : "none", opacity: String(open), transform: `translate(${dx}px, ${dy}px) scale(${growth})` },
        shot: shown,
        line: hidden,
        version: hidden,
        caption: hidden,
      },
    };
  });

  const outroLength = 4.0;
  await render("outro", outroLength, (t) => ({
    classes: { backdrop: "", win: "" },
    texts: { line: "Agents write the code. You stay in control.", version: "TeaIDE 0.1" },
    styles: {
      backdrop: { opacity: "1" },
      win: hidden,
      shadow: hidden,
      cursor: hidden,
      caption: hidden,
      icon: { display: "block", top: "40%", width: "240px", height: "240px", margin: "-120px 0 0 -120px", opacity: String(ease(t / 0.6)), transform: `scale(${0.94 + 0.06 * ease(t / 0.8)})`, filter: "none" },
      line: { display: "block", opacity: String(ease((t - 0.55) / 0.6)), transform: `translateY(${10 * (1 - ease((t - 0.55) / 0.6))}px)` },
      version: { display: "block", opacity: String(ease((t - 1.5) / 0.6)) },
    },
  }));

  const last = frames.at(-1);
  const list = frames.map((frame, index) => `file '${frame.file}'\nduration ${((frames[index + 1]?.at ?? last.at + 0.5) - frame.at).toFixed(4)}`);
  writeFileSync(join(media, "frames.txt"), `ffconcat version 1.0\n${list.join("\n")}\nfile '${last.file}'\n`);
  run([
    "-f", "concat", "-safe", "0", "-i", join(media, "frames.txt"),
    "-loop", "1", "-i", join(media, "chrome.png"),
    "-filter_complex", `[0]fps=${fps},scale=${content.width}:${content.height}:flags=lanczos,pad=${size.width}:${size.height}:${content.x}:${content.y}:black[app];[app][1]overlay=0:0:shortest=1,format=yuv420p`,
    ...encode, join(media, "app.mp4"),
  ]);

  const at = (name, shift = 0) => {
    if (marks[name] === undefined) throw new Error(`no mark ${name}`);
    return marks[name] - t0 + shift;
  };
  const captions = {
    trust: { text: "Nothing runs until you trust the folder", from: at("trust", 0.3), to: at("trust", 3.2) },
    maker: { text: "A widget from one sentence — type-checked, run on live data, design-checked", from: at("lab-sent", 0.6), to: at("lab-asked", 1.6) },
    live: { text: "Live answers from sqlgg's own CLI: errors at their line, any dialect, any language", from: at("lab-error", -0.4), to: at("lab-language", 1.8) },
    layout: { text: "The IDE rearranges itself by words", from: at("layout-sent", 0.2), to: at("layout-done", 0.6) },
    agents: { text: "Agents work on their own branch; you review with evidence", from: at("agent-done", -1.2), to: at("accepted", 0.4) },
  };
  for (const [name, caption] of Object.entries(captions)) {
    await set({ classes: { backdrop: "", win: "" }, texts: { caption: caption.text }, styles: { backdrop: hidden, shadow: hidden, win: hidden, icon: hidden, cursor: hidden, line: hidden, version: hidden, caption: { display: "flex" } } });
    await page.screenshot({ path: join(media, `caption-${name}.png`), omitBackground: true });
  }
  await page.close();

  const cut = (name, parts) => {
    const clips = parts.map((part, index) => {
      if (part.file) return { ...part, length: part.length };
      const file = join(media, `${name}-${index}.mp4`);
      run(["-ss", part.from.toFixed(3), "-to", part.to.toFixed(3), "-i", join(media, "app.mp4"), ...encode, file]);
      return { ...part, file, length: part.to - part.from };
    });
    const starts = [];
    let length = 0;
    const graph = clips.map((_, index) => `[${index}:v]setpts=PTS-STARTPTS,fps=${fps},settb=AVTB,format=yuv420p[v${index}]`);
    let label = "v0";
    clips.forEach((clip, index) => {
      if (index === 0) {
        starts.push(0);
        length = clip.length;
        return;
      }
      const joined = `j${index}`;
      if (clip.join === "cut") {
        graph.push(`[${label}][v${index}]concat=n=2:v=1:a=0,settb=AVTB[${joined}]`);
        starts.push(length);
        length += clip.length;
      } else {
        graph.push(`[${label}][v${index}]xfade=transition=fade:duration=${fade}:offset=${(length - fade).toFixed(3)}[${joined}]`);
        starts.push(length - fade);
        length += clip.length - fade;
      }
      label = joined;
    });
    const shown = parts
      .flatMap((part, index) =>
        (part.captions ?? []).map((key) => {
          const caption = captions[key];
          const from = starts[index] + Math.max(caption.from, part.from) - part.from;
          const to = starts[index] + Math.min(caption.to, part.to) - part.from;
          return { key, from, to };
        }),
      )
      .filter((caption) => caption.to - caption.from > 1);
    const inputs = [...clips.flatMap((clip) => ["-i", clip.file]), ...shown.flatMap((caption) => ["-loop", "1", "-t", (caption.to - caption.from).toFixed(3), "-i", join(media, `caption-${caption.key}.png`)])];
    shown.forEach((caption, index) => {
      const input = clips.length + index;
      const span = caption.to - caption.from;
      graph.push(`[${input}:v]format=rgba,fade=t=in:st=0:d=0.35:alpha=1,fade=t=out:st=${(span - 0.4).toFixed(3)}:d=0.4:alpha=1,setpts=PTS-STARTPTS+${caption.from.toFixed(3)}/TB[c${index}]`);
      graph.push(`[${label}][c${index}]overlay=0:0:eof_action=pass[o${index}]`);
      label = `o${index}`;
    });
    graph.push(`[${label}]format=yuv420p[final]`);
    const file = join(out, `${name}.mp4`);
    run([...inputs, "-filter_complex", graph.join(";"), "-map", "[final]", ...encode, "-movflags", "+faststart", file]);
    return { file, length };
  };

  const intro = { file: join(media, "intro.mp4"), length: introLength };
  const outro = { file: join(media, "outro.mp4"), length: outroLength };
  const full = cut("teaide-promo", [
    intro,
    { join: "cut", from: 0, to: at("lab-asked", 2.2), captions: ["trust", "maker"] },
    { from: at("lab-open", -2.4), to: at("lab-language", 1.2), captions: ["live"] },
    { from: at("board-sent", -1.4), to: at("board-sent", 2.0) },
    { from: at("show-typing", -0.6), to: at("layout-done", 0.4), captions: ["layout"] },
    { from: at("agent-typing", -1.0), to: at("agent-sent", 2.8) },
    { from: at("agent-done", -1.4), to: at("review", 4.4), captions: ["agents"] },
    { from: at("bring-preview", -0.6), to: at("end") },
    outro,
  ]);
  const short = cut("teaide-promo-30s", [
    intro,
    { join: "cut", from: 0, to: 0.8 },
    { from: at("trust", -0.2), to: at("trust", 3.2), captions: ["trust"] },
    { from: at("lab-asked", -3.2), to: at("lab-asked", 2.4), captions: ["maker"] },
    { from: at("lab-error", -0.3), to: at("lab-dialect", 0.6) },
    { from: at("layout-sent", -0.4), to: at("layout-done", -0.4), captions: ["layout"] },
    { from: at("review", -0.3), to: at("review", 4.4), captions: ["agents"] },
    outro,
  ]);
  return { full, short };
};
