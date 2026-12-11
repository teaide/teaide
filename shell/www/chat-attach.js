// <x-chat-attach> is the Chats composer's box: Attach opens the file picker, and files picked, pasted or dropped on it
// are read and told to the app as a "chat-attached" event ({ name, media, data }, data a data: URL) for each file.
// <x-chat-image file="<sha256>.png" alt="…"> draws a picture kept with a chat, from the core's /attachments/<file>
// with this page's token (a paired device's cookie stands in for it); <x-chat-image src="data:…"> draws a draft's.
// A click opens it full size over the page; Esc or a click closes it.
customElements.define(
  "x-chat-attach",
  class extends HTMLElement {
    #lifetime;

    connectedCallback() {
      this.#lifetime = new AbortController();
      const { signal } = this.#lifetime;
      this.addEventListener("click", (event) => {
        if (event.target.closest("[data-attach]")) this.querySelector("[data-attach-files]")?.click();
      }, { signal });
      this.addEventListener("change", (event) => {
        if (!event.target.matches("[data-attach-files]")) return;
        this.#read(event.target.files);
        event.target.value = "";
      }, { signal });
      this.addEventListener("paste", (event) => {
        const files = event.clipboardData?.files;
        if (!files?.length) return;
        event.preventDefault();
        this.#read(files);
      }, { signal });
      this.addEventListener("dragover", (event) => {
        if (![...(event.dataTransfer?.types ?? [])].includes("Files")) return;
        event.preventDefault();
        this.toggleAttribute("data-dropping", true);
      }, { signal });
      this.addEventListener("dragleave", () => this.removeAttribute("data-dropping"), { signal });
      this.addEventListener("drop", (event) => {
        this.removeAttribute("data-dropping");
        if (!event.dataTransfer?.files.length) return;
        event.preventDefault();
        this.#read(event.dataTransfer.files);
      }, { signal });
    }

    disconnectedCallback() {
      this.#lifetime.abort();
    }

    #read(files) {
      for (const file of files) {
        const reader = new FileReader();
        reader.addEventListener("load", () => {
          if (!this.isConnected) return;
          this.dispatchEvent(new CustomEvent("chat-attached", {
            bubbles: true,
            detail: { name: file.name || "file", media: (file.type || "").split(";")[0], data: String(reader.result) },
          }));
        }, { once: true });
        reader.readAsDataURL(file);
      }
    }
  },
);

customElements.define(
  "x-chat-image",
  class extends HTMLElement {
    static observedAttributes = ["file", "src", "alt"];

    connectedCallback() {
      this.draw();
    }

    attributeChangedCallback() {
      if (this.isConnected) this.draw();
    }

    address() {
      const file = this.getAttribute("file");
      if (file !== null) {
        if (!/^[0-9a-f]{64}\.[a-z0-9]{1,5}$/.test(file)) return "";
        const token = new URLSearchParams(location.search).get("token");
        return `attachments/${file}${token ? `?token=${encodeURIComponent(token)}` : ""}`;
      }
      const src = this.getAttribute("src") ?? "";
      return /^data:image\//.test(src) ? src : "";
    }

    draw() {
      const address = this.address();
      const alt = this.getAttribute("alt") ?? "";
      if (!address) {
        this.replaceChildren();
        return;
      }
      const shown = this.querySelector(":scope > button > img");
      if (shown?.getAttribute("src") === address) {
        shown.alt = alt;
        return;
      }
      const image = document.createElement("img");
      image.src = address;
      image.alt = alt;
      image.decoding = "async";
      const open = document.createElement("button");
      open.type = "button";
      open.setAttribute("aria-label", `Open ${alt || "picture"} full size`);
      open.append(image);
      open.addEventListener("click", () => this.open(address, alt));
      this.replaceChildren(open);
    }

    open(address, alt) {
      const dialog = document.createElement("dialog");
      dialog.className = "ch-lightbox";
      dialog.setAttribute("aria-label", alt || "Picture");
      const image = document.createElement("img");
      image.src = address;
      image.alt = alt;
      dialog.append(image);
      dialog.addEventListener("click", () => dialog.close());
      dialog.addEventListener("close", () => dialog.remove(), { once: true });
      document.body.append(dialog);
      dialog.showModal();
    }
  },
);
