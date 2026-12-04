// <x-drawing> draws a widget's canvas (Widget.drawing, teagent's Canvas, R-T174): the shell's Drawing.elm sets its
// `drawing` property to the canvas as the display channel carries it. It lives inside a widget's view, which is a
// surface of the layer (layer.js, docs/os.md §4.5), so moving or rearranging the view keeps this element, its GL
// context, its compiled shaders and its clock.
//   size     as wide as its slot and as tall as the canvas says, in CSS pixels; the backing store is that times
//            devicePixelRatio, resized with the slot and when the ratio changes, each side capped by the GPU's limits.
//            WebGL draws clip space over the whole box; Canvas 2D draws the canvas's coordinates at one scale, the
//            larger that fits, from the top left.
//   WebGL    each shader pair is compiled once per context, cached by a digest of its sources; meshes are uploaded
//            when they change; a frame only sets uniforms and draws. `Time` uniforms read the shell's clock, seconds
//            since the element first drew, and only a picture that reads one asks for frames, and only while seen.
//   limits   a canvas side over 16384 (as the host's Canvas.of_value), or meshes over 4,194,304 floats (a widget's
//            32 MiB of space at 8 bytes a number, as the interpreter counts it), is not drawn; a notice says so.
//            Canvas 2D draws images from data: URLs only, so a picture cannot reach the network.
//   lost     a lost context is restored: the programs and buffers are made again and the frame redrawn.
//   pointer  when the canvas has a handler, a press, a release and the moves while pressed (at most one a frame) say
//            drawing-pointer {press: {tag}, x, y}, in the canvas's own coordinates.
//   motion   with prefers-reduced-motion the clock stands still until the person presses Play; Pause stops it again.
globalThis.TeaideDrawing = { side: 16384, floats: (32 * 1024 * 1024) / 8 };

customElements.define(
  "x-drawing",
  class extends HTMLElement {
    set drawing(drawing) {
      this.held = drawing;
      if (!this.isConnected) return;
      this.style.height = `${drawing.height}px`;
      const kind = drawing.picture.meshes ? "gl" : "2d";
      if (this.dataset.kind !== kind) {
        const canvas = document.createElement("canvas");
        if (kind === "gl") {
          canvas.addEventListener("webglcontextlost", (event) => {
            event.preventDefault();
            this.gl = null;
            this.programs.clear();
            this.buffers = null;
            this.dataset.context = "lost";
          });
          canvas.addEventListener("webglcontextrestored", () => {
            this.gl = canvas.getContext("webgl", this.wanted);
            this.dataset.context = "restored";
            this.paint();
          });
        }
        this.canvas?.remove();
        this.shadowRoot.prepend(canvas);
        this.canvas = canvas;
        this.wanted = { alpha: true, premultipliedAlpha: true, antialias: true, preserveDrawingBuffer: true };
        this.gl = kind === "gl" ? canvas.getContext("webgl", this.wanted) : null;
        this.programs.clear();
        this.buffers = null;
        this.meshKey = undefined;
        this.dataset.kind = kind;
      }
      const meshes = drawing.picture.meshes ? JSON.stringify(drawing.picture.meshes) : null;
      if (meshes !== this.meshKey) {
        this.meshKey = meshes;
        if (this.gl && this.buffers) for (const mesh of this.buffers) for (const { buffer } of mesh.attributes) this.gl.deleteBuffer(buffer);
        this.buffers = null;
      }
      this.reads = (drawing.picture.uniforms ?? []).some((uniform) => uniform.kind === "time") ? "time" : "nothing";
      this.canvas.style.cursor = drawing.pointer ? "crosshair" : "";
      this.motion();
      this.fit();
    }
    get drawing() {
      return this.held;
    }

    connectedCallback() {
      if (Object.hasOwn(this, "drawing")) {
        const early = this.drawing;
        delete this.drawing;
        this.held = early;
      }
      if (!this.shadowRoot) {
        const root = this.attachShadow({ mode: "open" });
        root.innerHTML = `<style>
          :host { display: block; position: relative; inline-size: 100%; min-inline-size: 0; contain: layout paint; }
          canvas { display: block; inline-size: 100%; block-size: 100%; touch-action: none; }
          .notice { position: absolute; inset: 0; display: flex; align-items: center; padding: 0 16px; font: 400 0.875rem/1.28572 var(--cds-font-family, "IBM Plex Sans", sans-serif); letter-spacing: 0.16px; color: var(--cds-text-secondary, #c6c6c6); }
          .notice[hidden], .play[hidden] { display: none; }
          .play { position: absolute; inset-block-start: 8px; inset-inline-end: 8px; inline-size: 32px; block-size: 32px; display: grid; place-items: center; padding: 0; border: 0; background: var(--cds-layer-01, #262626); color: var(--cds-icon-primary, #f4f4f4); cursor: pointer; }
          .play:hover { background: var(--cds-layer-hover-01, #333); }
          .play:focus-visible { outline: 2px solid var(--cds-focus, #fff); outline-offset: -2px; }
          .play svg { inline-size: 16px; block-size: 16px; fill: currentColor; }
        </style><div class="notice" hidden></div><button class="play" type="button" hidden></button>`;
        this.notice = root.querySelector(".notice");
        this.play = root.querySelector(".play");
        this.started = null;
        this.stood = 0;
        this.clock = "running";
        this.chosen = null;
        this.frame = 0;
        this.sight = "seen";
        this.programs = new Map();
        this.buffers = null;
        this.images = new Map();
        this.reduced = matchMedia("(prefers-reduced-motion: reduce)");
        this.reduced.addEventListener("change", () => this.motion());
        this.play.addEventListener("click", () => {
          this.chosen = this.clock === "running" ? "paused" : "running";
          this.motion();
        });
        let pressed = null;
        let pending = null;
        let frame = 0;
        const at = (event) => {
          const drawing = this.held;
          const box = this.getBoundingClientRect();
          const x = event.clientX - box.left;
          const y = event.clientY - box.top;
          if (drawing.picture.meshes) return { x: (x * drawing.width) / box.width, y: (y * drawing.height) / box.height };
          const scale = this.scale(drawing);
          return { x: x / scale, y: y / scale };
        };
        const say = (tag, point) => this.dispatchEvent(new CustomEvent("drawing-pointer", { detail: { press: { tag }, x: point.x, y: point.y }, bubbles: true }));
        this.addEventListener("pointerdown", (event) => {
          if (!this.held?.pointer || event.button !== 0 || event.composedPath()[0] !== this.canvas) return;
          pressed = event.pointerId;
          this.setPointerCapture(event.pointerId);
          say("down", at(event));
        });
        this.addEventListener("pointermove", (event) => {
          if (pressed !== event.pointerId) return;
          pending = at(event);
          if (frame !== 0) return;
          frame = requestAnimationFrame(() => {
            frame = 0;
            if (pending !== null && pressed !== null) say("move", pending);
            pending = null;
          });
        });
        const released = (event) => {
          if (pressed !== event.pointerId) return;
          pressed = null;
          pending = null;
          say("up", at(event));
        };
        this.addEventListener("pointerup", released);
        this.addEventListener("pointercancel", released);
        this.sizes = new ResizeObserver(() => this.fit());
        this.watched = new IntersectionObserver((entries) => {
          this.sight = entries.at(-1).isIntersecting ? "seen" : "unseen";
          this.motion();
        });
      }
      this.sizes.observe(this);
      this.watched.observe(this);
      this.ratio();
      if (this.held) this.drawing = this.held;
    }
    disconnectedCallback() {
      this.sizes?.unobserve(this);
      this.watched?.unobserve(this);
      cancelAnimationFrame(this.frame);
      this.frame = 0;
    }

    ratio() {
      this.ratioWatch?.removeEventListener("change", this.ratioChanged);
      this.ratioChanged ??= () => {
        this.fit();
        this.ratio();
      };
      this.ratioWatch = matchMedia(`(resolution: ${devicePixelRatio}dppx)`);
      this.ratioWatch.addEventListener("change", this.ratioChanged);
    }

    fit() {
      if (!this.held || !this.canvas) return;
      const box = this.getBoundingClientRect();
      if (box.width === 0 || box.height === 0) return;
      const gl = this.gl;
      const most = gl ? Math.min(TeaideDrawing.side, gl.getParameter(gl.MAX_RENDERBUFFER_SIZE), ...gl.getParameter(gl.MAX_VIEWPORT_DIMS)) : TeaideDrawing.side;
      const width = Math.max(1, Math.min(most, Math.round(box.width * devicePixelRatio)));
      const height = Math.max(1, Math.min(most, Math.round(box.height * devicePixelRatio)));
      if (this.canvas.width !== width || this.canvas.height !== height) {
        this.canvas.width = width;
        this.canvas.height = height;
      }
      this.paint();
    }

    seconds() {
      const now = performance.now();
      this.started ??= now;
      return this.clock === "running" ? (now - this.started) / 1000 : this.stood;
    }

    motion() {
      if (!this.play) return;
      const still = this.reduced.matches && this.chosen === null ? "paused" : (this.chosen ?? "running");
      if (still !== this.clock) {
        const now = performance.now();
        this.started ??= now;
        if (still === "paused") this.stood = (now - this.started) / 1000;
        else this.started = now - this.stood * 1000;
        this.clock = still;
      }
      this.dataset.clock = this.reads === "time" ? this.clock : "none";
      const offered = this.reads === "time" && (this.reduced.matches || this.chosen !== null);
      this.play.hidden = !offered;
      if (offered) {
        const playing = this.clock === "running";
        this.play.setAttribute("aria-label", playing ? "Pause the animation" : "Play the animation");
        this.play.title = playing ? "Pause" : "Play";
        this.play.innerHTML = playing
          ? '<svg viewBox="0 0 32 32" aria-hidden="true"><path d="M12 6h-2a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h2a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2zm10 0h-2a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h2a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2z"/></svg>'
          : '<svg viewBox="0 0 32 32" aria-hidden="true"><path d="M7 28a1 1 0 0 1-1-1V5a1 1 0 0 1 1.48-.88l20 11a1 1 0 0 1 0 1.76l-20 11A1 1 0 0 1 7 28z"/></svg>';
      }
      const wanted = this.reads === "time" && this.clock === "running" && this.sight === "seen" && this.isConnected;
      if (wanted && this.frame === 0) {
        const tick = () => {
          this.frame = requestAnimationFrame(tick);
          this.paint();
        };
        this.frame = requestAnimationFrame(tick);
      } else if (!wanted && this.frame !== 0) {
        cancelAnimationFrame(this.frame);
        this.frame = 0;
      }
    }

    notify(text) {
      this.notice.hidden = text === null;
      this.notice.textContent = text ?? "";
      this.canvas.hidden = text !== null;
    }

    paint() {
      const drawing = this.held;
      if (!drawing || !this.isConnected || !this.canvas) return;
      const { side, floats } = TeaideDrawing;
      const held = (drawing.picture.meshes ?? []).reduce((sum, mesh) => sum + mesh.attributes.reduce((total, attribute) => total + attribute.data.length, 0), 0);
      const refused =
        drawing.width > side || drawing.height > side
          ? `This canvas is ${drawing.width} by ${drawing.height} pixels; a side may be at most ${side}.`
          : held > floats
            ? `This canvas's meshes hold ${held} numbers, more than the ${floats} a widget may draw.`
            : null;
      this.notify(refused);
      if (refused !== null) return;
      if (!drawing.picture.meshes) {
        const context = this.canvas.getContext("2d");
        if (!context) return;
        const scale = this.scale(drawing) * devicePixelRatio;
        const css = (colour) => {
          const [red, green, blue, alpha] = Array.isArray(colour) ? colour : [colour.red, colour.green, colour.blue, colour.alpha];
          return `rgba(${Math.round(red * 255)}, ${Math.round(green * 255)}, ${Math.round(blue * 255)}, ${alpha})`;
        };
        const family = getComputedStyle(this).fontFamily;
        context.setTransform(1, 0, 0, 1, 0, 0);
        context.clearRect(0, 0, this.canvas.width, this.canvas.height);
        context.setTransform(scale, 0, 0, scale, 0, 0);
        for (const shape of drawing.picture.shapes) {
          if (shape.path) {
            context.beginPath();
            for (const [tag, ...at] of shape.path) {
              if (tag === "move") context.moveTo(at[0], at[1]);
              else if (tag === "line") context.lineTo(at[0], at[1]);
              else if (tag === "quad") context.quadraticCurveTo(at[0], at[1], at[2], at[3]);
              else if (tag === "cubic") context.bezierCurveTo(at[0], at[1], at[2], at[3], at[4], at[5]);
              else if (tag === "arc") context.arc(at[0], at[1], at[2], at[3], at[4]);
              else if (tag === "close") context.closePath();
            }
            if (shape.fill) {
              context.fillStyle = css(shape.fill);
              context.fill();
            }
            if (shape.stroke) {
              context.strokeStyle = css(shape.stroke.color);
              context.lineWidth = shape.stroke.width;
              context.stroke();
            }
          } else if (shape.text) {
            context.fillStyle = css(shape.text.color);
            context.font = `${shape.text.size}px ${family}`;
            context.textBaseline = "alphabetic";
            context.fillText(shape.text.text, shape.text.x, shape.text.y);
          } else if (shape.image && shape.image.source.startsWith("data:image/")) {
            const image = this.images.get(shape.image.source) ?? (() => {
              const made = new Image();
              made.decoding = "async";
              made.addEventListener("load", () => this.paint(), { once: true });
              made.src = shape.image.source;
              this.images.set(shape.image.source, made);
              return made;
            })();
            if (image.complete && image.naturalWidth > 0 && image.naturalWidth * image.naturalHeight <= TeaideDrawing.side * TeaideDrawing.side) context.drawImage(image, shape.image.x, shape.image.y, shape.image.width, shape.image.height);
          }
        }
        return;
      }
      const gl = this.gl;
      if (!gl || gl.isContextLost()) return;
      const picture = drawing.picture;
      const digest = (text) => {
        let first = 0xdeadbeef;
        let second = 0x41c6ce57;
        for (let at = 0; at < text.length; at++) {
          const code = text.charCodeAt(at);
          first = Math.imul(first ^ code, 2654435761);
          second = Math.imul(second ^ code, 1597334677);
        }
        first = Math.imul(first ^ (first >>> 16), 2246822507) ^ Math.imul(second ^ (second >>> 13), 3266489909);
        second = Math.imul(second ^ (second >>> 16), 2246822507) ^ Math.imul(first ^ (first >>> 13), 3266489909);
        return (4294967296 * (2097151 & second) + (first >>> 0)).toString(36);
      };
      const key = digest(`${picture.vertex}\u0000${picture.fragment}`);
      let found = this.programs.get(key);
      if (found === undefined || found.vertex !== picture.vertex || found.fragment !== picture.fragment) {
        const shader = (kind, source) => {
          const made = gl.createShader(kind);
          gl.shaderSource(made, source);
          gl.compileShader(made);
          return made;
        };
        const vertex = shader(gl.VERTEX_SHADER, picture.vertex);
        const fragment = shader(gl.FRAGMENT_SHADER, picture.fragment);
        const program = gl.createProgram();
        gl.attachShader(program, vertex);
        gl.attachShader(program, fragment);
        gl.linkProgram(program);
        const linked = gl.getProgramParameter(program, gl.LINK_STATUS);
        const report = linked ? null : gl.getProgramInfoLog(program) || gl.getShaderInfoLog(vertex) || gl.getShaderInfoLog(fragment) || "the shaders do not link";
        gl.deleteShader(vertex);
        gl.deleteShader(fragment);
        found = { vertex: picture.vertex, fragment: picture.fragment, program: linked ? program : null, report, attributes: new Map(), uniforms: new Map() };
        this.programs.set(key, found);
        this.dataset.compiled = String(Number(this.dataset.compiled ?? 0) + 1);
      }
      if (found.report !== null) {
        this.notify(`This canvas's shaders do not compile on this device: ${found.report}`);
        return;
      }
      gl.useProgram(found.program);
      if (this.buffers === null)
        this.buffers = picture.meshes.map((mesh) => ({
          mode: { triangles: gl.TRIANGLES, triangleStrip: gl.TRIANGLE_STRIP, triangleFan: gl.TRIANGLE_FAN, lines: gl.LINES, lineStrip: gl.LINE_STRIP, points: gl.POINTS }[mesh.mode],
          vertices: mesh.vertices,
          attributes: mesh.attributes.map((attribute) => {
            const buffer = gl.createBuffer();
            gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
            gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(attribute.data), gl.STATIC_DRAW);
            return { name: attribute.name, size: attribute.size, buffer };
          }),
        }));
      const located = (table, name, find) => {
        if (!table.has(name)) table.set(name, find(name));
        return table.get(name);
      };
      const time = this.seconds();
      for (const uniform of picture.uniforms) {
        const at = located(found.uniforms, uniform.name, (name) => gl.getUniformLocation(found.program, name));
        if (at === null) continue;
        const values = uniform.values;
        if (uniform.kind === "time") gl.uniform1f(at, time);
        else if (uniform.kind === "float") gl.uniform1f(at, values[0]);
        else if (uniform.kind === "vec2") gl.uniform2f(at, values[0], values[1]);
        else if (uniform.kind === "vec3") gl.uniform3f(at, values[0], values[1], values[2]);
        else if (uniform.kind === "vec4") gl.uniform4f(at, values[0], values[1], values[2], values[3]);
        else if (uniform.kind === "mat4") gl.uniformMatrix4fv(at, false, new Float32Array(values));
      }
      gl.viewport(0, 0, this.canvas.width, this.canvas.height);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT);
      gl.enable(gl.BLEND);
      gl.blendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
      for (const mesh of this.buffers) {
        const enabled = [];
        for (const attribute of mesh.attributes) {
          const at = located(found.attributes, attribute.name, (name) => gl.getAttribLocation(found.program, name));
          if (at < 0) continue;
          gl.bindBuffer(gl.ARRAY_BUFFER, attribute.buffer);
          gl.enableVertexAttribArray(at);
          gl.vertexAttribPointer(at, attribute.size, gl.FLOAT, false, 0, 0);
          enabled.push(at);
        }
        if (mesh.vertices > 0) gl.drawArrays(mesh.mode, 0, mesh.vertices);
        for (const at of enabled) gl.disableVertexAttribArray(at);
      }
    }

    scale(drawing) {
      const box = this.getBoundingClientRect();
      return Math.min(box.width / drawing.width, box.height / drawing.height);
    }

  },
);
