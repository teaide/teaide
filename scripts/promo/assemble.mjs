// Turns the recordings (the screencast frames and the story's marks) into the promo's cuts: the intro, the app framed
// as a macOS window, the captions, the explainer cards and the outro, joined by ffmpeg.
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const size = { width: 1920, height: 1080 };
const fps = 30;
const fade = 0.25;
const win = { x: 192, y: 50, width: 1536, bar: 30, height: 864, radius: 10 };
const content = { x: win.x, y: win.y + win.bar, width: win.width, height: win.height };

export const assemble = async ({ browser, work, out, recordings, build, root, ffmpeg }) => {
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
  const first = readFileSync(recordings[0].frames[0].file).toString("base64");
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

  const reels = recordings.map((recording, index) => {
    const { frames: shot, marks: marked } = recording;
    const name = index === 0 ? "app" : `app${index + 1}`;
    const last = shot.at(-1);
    const list = shot.map((frame, at) => `file '${frame.file}'\nduration ${((shot[at + 1]?.at ?? last.at + 0.5) - frame.at).toFixed(4)}`);
    writeFileSync(join(media, `${name}.txt`), `ffconcat version 1.0\n${list.join("\n")}\nfile '${last.file}'\n`);
    run([
      "-f", "concat", "-safe", "0", "-i", join(media, `${name}.txt`),
      "-loop", "1", "-i", join(media, "chrome.png"),
      "-filter_complex", `[0]fps=${fps},scale=${content.width}:${content.height}:flags=lanczos,pad=${size.width}:${size.height}:${content.x}:${content.y}:black[app];[app][1]overlay=0:0:shortest=1,format=yuv420p`,
      ...encode, join(media, `${name}.mp4`),
    ]);
    return { file: join(media, `${name}.mp4`), marks: marked, t0: shot[0].at };
  });

  const at = (name, shift = 0, reel = 0) => {
    if (reels[reel].marks[name] === undefined) throw new Error(`no mark ${name}`);
    return reels[reel].marks[name] - reels[reel].t0 + shift;
  };
  const second = (name, shift = 0) => at(name, shift, 1);
  const third = (name, shift = 0) => at(name, shift, 2);
  const asked = reels[2].marks["consent-card"] !== undefined;
  const last = reels[2].marks["slack-posted"] === undefined ? "slack-typed" : "slack-posted";
  const captions = {
    trust: { text: "Nothing runs until you trust the folder", from: at("trust", 0.3), to: at("trust", 3.2) },
    maker: { text: "A widget from one sentence — type-checked, run on live data, design-checked", from: at("lab-sent", 0.6), to: at("lab-asked", 1.6) },
    live: { text: "Live answers from sqlgg's own CLI: errors at their line, any dialect, any language", from: at("lab-error", -0.4), to: at("lab-language", 1.8) },
    layout: { text: "The IDE rearranges itself by words", from: at("layout-sent", 0.2), to: at("layout-done", 0.6) },
    agents: { text: "Agents work on their own branch; you review with evidence", from: at("agent-done", -1.2), to: at("accepted", 0.4) },
    looks: { reel: 1, text: "Ask the IDE to change how it looks — it is made of widgets too", from: second("tiles-sent", -0.4), to: second("tiled-shown", 1.8) },
    changes: { reel: 1, text: "Your own edits: stage and commit, beside the agents' work", from: second("changes", -0.4), to: second("committed", 0.8) },
    budget: { reel: 1, text: "Every goal runs inside a budget; raise it to go on", from: second("budget-stopped", -1.2), to: second("budget-done", 1.2) },
    slack: { reel: 2, text: "Your team's Slack, inside the IDE — just another Elm widget", from: third("slack-picking", 0.2), to: asked ? third("slack-sent", 0.2) : third(last, 1.8) },
    ...(asked ? { consent: { reel: 2, text: "Sending asks first — nothing leaves without your yes", from: third("slack-sent", 0.2), to: third("slack-posted", 1.6) } } : {}),
    todo: { reel: 2, text: "A TodoMVC from one sentence: try it, then keep it", from: third("todo-sent", 0.2), to: third("todo-kept", 1.2) },
  };
  for (const [name, caption] of Object.entries(captions)) {
    await set({ classes: { backdrop: "", win: "" }, texts: { caption: caption.text }, styles: { backdrop: hidden, shadow: hidden, win: hidden, icon: hidden, cursor: hidden, line: hidden, version: hidden, caption: { display: "flex" } } });
    await page.screenshot({ path: join(media, `caption-${name}.png`), omitBackground: true });
  }
  await page.close();

  const cardLength = 4.2;
  const board = await browser.newPage({ viewport: size, deviceScaleFactor: 1 });
  await board.setContent(cardsPage(faces));
  await board.evaluate(() => document.fonts.ready);
  const cards = [];
  for (const card of [0, 1, 2, 3]) {
    const folder = join(media, `card${card}`);
    mkdirSync(folder);
    for (let index = 0; index < Math.round(cardLength * fps); index++) {
      await board.evaluate(({ card, t }) => window.draw(card, t), { card, t: index / fps });
      await board.screenshot({ path: join(folder, `${String(index).padStart(5, "0")}.jpg`), type: "jpeg", quality: 95 });
    }
    run(["-framerate", String(fps), "-i", join(folder, "%05d.jpg"), ...encode, join(media, `card${card}.mp4`)]);
    cards.push({ file: join(media, `card${card}.mp4`), length: cardLength });
  }
  await board.close();

  const cut = (name, parts) => {
    const clips = parts.map((part, index) => {
      if (part.file) return { ...part, length: part.length };
      const file = join(media, `${name}-${index}.mp4`);
      run(["-ss", part.from.toFixed(3), "-to", part.to.toFixed(3), "-i", reels[part.reel ?? 0].file, ...encode, file]);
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
      .filter((caption) => caption.to - caption.from > 1)
      .reduce((merged, caption) => {
        const last = merged.at(-1);
        return last?.key === caption.key && caption.from <= last.to + 0.3 ? [...merged.slice(0, -1), { ...last, to: caption.to }] : [...merged, caption];
      }, []);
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
  const live = [
    { reel: 2, from: third("todo-typing", -0.8), to: third("todo-sent", 2.4), captions: ["todo"] },
    { reel: 2, from: third("todo-asked", -1.0), to: third("todo-kept", 1.2), captions: ["todo"] },
    { reel: 2, from: third("slack-picking", -0.5), to: third("slack-picking", 0.7), captions: ["slack"] },
    { reel: 2, from: third("slack-channel", -0.2), to: third("slack-channel", 2.4), captions: ["slack"] },
    { reel: 2, from: third("slack-typing", -0.5), to: third(last, 2.0), captions: asked ? ["slack", "consent"] : ["slack"] },
  ];
  const appended = [
    { reel: 1, from: second("tiles-typing", -0.9), to: second("tiled-shown", 1.8), captions: ["looks"] },
    { reel: 1, from: second("changes", -0.9), to: second("committed", 0.8), captions: ["changes"] },
    { reel: 1, from: second("budget-stopped", -1.6), to: second("budget-done", 1.2), captions: ["budget"] },
  ];
  const full = cut("teaide-promo", [
    intro,
    { join: "cut", from: 0, to: at("lab-asked", 2.2), captions: ["trust", "maker"] },
    { from: at("lab-open", -2.4), to: at("lab-language", 1.2), captions: ["live"] },
    { from: at("board-sent", -1.4), to: at("board-sent", 2.0) },
    { from: at("show-typing", -0.6), to: at("layout-done", 0.4), captions: ["layout"] },
    { from: at("agent-typing", -1.0), to: at("agent-sent", 2.8) },
    { from: at("agent-done", -1.4), to: at("review", 4.4), captions: ["agents"] },
    { from: at("bring-preview", -0.6), to: at("end") },
    ...live,
    ...appended,
    ...cards,
    outro,
  ]);
  const short = cut("teaide-promo-30s", [
    intro,
    { join: "cut", from: 0, to: 0.8 },
    { from: at("lab-asked", -3.2), to: at("lab-asked", 2.4), captions: ["maker"] },
    { from: at("lab-error", -0.3), to: at("lab-dialect", 0.3) },
    { reel: 2, from: third("todo-added", -1.0), to: third("todo-filtered", 0.9), captions: ["todo"] },
    { reel: 2, from: third("slack-channel", -0.4), to: third("slack-channel", 2.4), captions: ["slack"] },
    asked
      ? { reel: 2, from: third("consent-card", -0.2), to: third("slack-posted", 0.9), captions: ["consent"] }
      : { reel: 2, from: third("slack-typing", -0.2), to: third(last, 1.4), captions: ["slack"] },
    { from: at("review", -0.3), to: at("review", 4.4), captions: ["agents"] },
    outro,
  ]);
  const explainer = cut("teaide-explainer", [...cards, outro]);
  return [full, short, explainer];
};

const cardsPage = (faces) => `<!doctype html><html><head><meta charset="utf-8"><style>
  ${faces}
  html, body { margin: 0; width: 1920px; height: 1080px; overflow: hidden; background: #161616; color: #f4f4f4; font-family: "IBM Plex Sans", sans-serif; -webkit-font-smoothing: antialiased; }
  body { background: radial-gradient(1100px 700px at 18% 10%, #132322 0%, #161616 60%); }
  .card { position: absolute; inset: 0; display: none; }
  .eyebrow { position: absolute; left: 160px; top: 150px; font: 400 18px "IBM Plex Mono", monospace; color: #3ddbd9; letter-spacing: .06em; }
  .title { position: absolute; left: 160px; top: 186px; font-size: 60px; font-weight: 300; letter-spacing: -.01em; }
  .in { opacity: 0; transform: translateY(14px); }
  .box { position: absolute; top: 430px; width: 330px; height: 230px; background: #262626; box-shadow: inset 0 3px 0 #0f62fe; padding: 34px 30px; box-sizing: border-box; }
  .box.core { box-shadow: inset 0 3px 0 #3ddbd9; }
  .box b { display: block; font-size: 32px; font-weight: 600; margin-bottom: 16px; }
  .box span { display: block; font-size: 21px; line-height: 1.45; color: #c6c6c6; }
  .arrow { position: absolute; top: 544px; height: 2px; background: #6f6f6f; transform-origin: 0 50%; }
  .arrow::after { content: ""; position: absolute; right: -2px; top: -6px; border: 7px solid transparent; border-left: 10px solid #6f6f6f; border-right: 0; }
  .note { position: absolute; left: 160px; top: 760px; font-size: 24px; color: #a8a8a8; }
  .rail { position: absolute; left: 270px; top: 520px; width: 1380px; height: 2px; background: #393939; }
  .fill { position: absolute; left: 270px; top: 520px; height: 2px; background: #3ddbd9; }
  .node { position: absolute; top: 507px; width: 28px; height: 28px; margin-left: -14px; border-radius: 50%; background: #161616; border: 2px solid #6f6f6f; box-sizing: border-box; }
  .node.lit { border-color: #3ddbd9; background: #0b3a39; }
  .token { position: absolute; top: 511px; width: 20px; height: 20px; margin-left: -10px; border-radius: 50%; background: #3ddbd9; box-shadow: 0 0 0 6px rgba(61,219,217,.18), 0 0 24px rgba(61,219,217,.5); }
  .step { position: absolute; top: 566px; width: 210px; margin-left: -105px; text-align: center; }
  .step b { display: block; font-size: 24px; font-weight: 600; margin-bottom: 10px; color: #8d8d8d; }
  .step.lit b { color: #f4f4f4; }
  .step span { display: block; font-size: 18px; line-height: 1.4; color: #8d8d8d; }
  .cell { position: absolute; width: 470px; height: 200px; background: #262626; padding: 30px; box-sizing: border-box; }
  .cell i { display: block; width: 32px; height: 4px; background: #3ddbd9; margin-bottom: 22px; }
  .cell b { display: block; font-size: 27px; font-weight: 600; margin-bottom: 12px; }
  .cell span { display: block; font-size: 20px; line-height: 1.4; color: #c6c6c6; }
  .head { position: absolute; top: 380px; font: 400 20px "IBM Plex Mono", monospace; letter-spacing: .04em; }
  .row { position: absolute; left: 300px; width: 1320px; height: 104px; box-shadow: inset 0 -1px 0 #393939; }
  .row .them { position: absolute; left: 0; top: 34px; font-size: 30px; color: #8d8d8d; }
  .row .us { position: absolute; left: 700px; top: 34px; font-size: 30px; color: #f4f4f4; }
  .row .us::before { content: ""; position: absolute; left: -44px; top: 9px; width: 16px; height: 8px; border-left: 3px solid #3ddbd9; border-bottom: 3px solid #3ddbd9; transform: rotate(-45deg); }
</style></head><body>
  <div class="card" id="c0">
    <div class="eyebrow">HOW IT'S BUILT · 1/4</div>
    <div class="title">Four layers, one language of types</div>
    ${[
      ["Dartea", "Our Elm compiler: widgets and agent programs are typed Elm"],
      ["teagent", "Typed agent programs; every effect goes through the core"],
      ["TeaIDE core", "Local: files, git, LSP, worktrees, the journal"],
      ["The UI", "IBM Carbon, drawn from widgets that are data"],
    ]
      .map(([name, text], index) => `<div class="box in${index === 2 ? " core" : ""}" style="left:${195 + index * 400}px"><b>${name}</b><span>${text}</span></div>`)
      .join("")}
    ${[0, 1, 2].map((index) => `<div class="arrow" style="left:${195 + index * 400 + 336}px;width:58px"></div>`).join("")}
    <div class="note in">The model writes programs; the types decide what they may touch.</div>
  </div>
  <div class="card" id="c1">
    <div class="eyebrow">HOW A WIDGET IS BORN · 2/4</div>
    <div class="title">From one sentence to a checked widget</div>
    <div class="rail"></div><div class="fill"></div>
    ${[
      ["Sentence", "“Query Lab widget — …”"],
      ["Route", "a widget, not a code change"],
      ["Model writes Elm", "against typed integration answers"],
      ["Dartea checks", "types, or back to the model"],
      ["Live trial", "on the project's real data"],
      ["Design check", "geometry, contrast, a11y"],
      ["Keep", "you decide"],
    ]
      .map(([name, text], index) => `<div class="node" style="left:${270 + index * 230}px"></div><div class="step" style="left:${270 + index * 230}px"><b>${name}</b><span>${text}</span></div>`)
      .join("")}
    <div class="token"></div>
  </div>
  <div class="card" id="c2">
    <div class="eyebrow">WHY IT'S SAFE · 3/4</div>
    <div class="title">Control is built in, not bolted on</div>
    ${[
      ["Permissions in the types", "An agent program can only do what its type allows."],
      ["Outbound actions ask first", "Posting, sending and deploying wait for your yes."],
      ["Agents on their own branch", "Nothing lands in yours until you accept it."],
      ["Trust before anything runs", "A repository's tools, models and toolchains included."],
      ["Widgets are data, not HTML", "No scripts injected into the IDE."],
      ["A local core, your model", "Your code stays on your machine."],
    ]
      .map(([name, text], index) => `<div class="cell in" style="left:${225 + (index % 3) * 500}px;top:${370 + Math.floor(index / 3) * 230}px"><i></i><b>${name}</b><span>${text}</span></div>`)
      .join("")}
  </div>
  <div class="card" id="c3">
    <div class="eyebrow">THE DIFFERENCE · 4/4</div>
    <div class="title">Not another chat in an editor</div>
    <div class="head in" style="left:300px;color:#8d8d8d">TYPICAL AI IDE</div>
    <div class="head in" style="left:1000px;color:#3ddbd9">TEAIDE</div>
    ${[
      ["Writes into your files", "Works on its own branch"],
      ["Rules in a prompt", "Permissions in types"],
      ["A chat history", "A journal you can replay"],
      ["A fixed UI", "Rebuilt by words"],
    ]
      .map(([them, us], index) => `<div class="row in" style="top:${430 + index * 104}px"><span class="them">${them}</span><span class="us">${us}</span></div>`)
      .join("")}
  </div>
  <script>
    const clamp = (x) => Math.max(0, Math.min(1, x));
    const ease = (x) => 1 - Math.pow(1 - clamp(x), 3);
    const reveal = (node, t) => { node.style.opacity = String(ease(t / 0.45)); node.style.transform = "translateY(" + (14 * (1 - ease(t / 0.45))) + "px)"; };
    window.draw = (card, t) => {
      document.querySelectorAll(".card").forEach((node, index) => (node.style.display = index === card ? "block" : "none"));
      const root = document.getElementById("c" + card);
      const heading = ease(t / 0.4);
      root.querySelector(".title").style.opacity = String(heading);
      root.querySelector(".eyebrow").style.opacity = String(heading);
      if (card === 0) {
        root.querySelectorAll(".box").forEach((node, index) => reveal(node, t - 0.35 - index * 0.38));
        root.querySelectorAll(".arrow").forEach((node, index) => { const grow = ease((t - 0.6 - index * 0.38) / 0.3); node.style.transform = "scaleX(" + grow + ")"; node.style.opacity = String(grow); });
        reveal(root.querySelector(".note"), t - 2.0);
      }
      if (card === 1) {
        const steps = root.querySelectorAll(".step");
        const travel = clamp((t - 0.5) / 2.8);
        const position = travel * (steps.length - 1);
        root.querySelector(".token").style.left = 270 + position * 230 + "px";
        root.querySelector(".fill").style.width = position * 230 + "px";
        root.querySelectorAll(".node").forEach((node, index) => node.classList.toggle("lit", position >= index - 0.02));
        steps.forEach((node, index) => { node.classList.toggle("lit", position >= index - 0.02); node.style.opacity = String(0.55 + 0.45 * ease(t / 0.4)); });
      }
      if (card === 2) root.querySelectorAll(".cell").forEach((node, index) => reveal(node, t - 0.35 - index * 0.22));
      if (card === 3) root.querySelectorAll(".in").forEach((node, index) => reveal(node, t - 0.3 - index * 0.3));
    };
  </script>
</body></html>`;
