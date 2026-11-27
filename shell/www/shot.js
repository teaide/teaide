// <x-shot shot="sh41-1440x900" label="before"> draws a screenshot an agent or the person took (design.screenshot,
// design.critique), from the core's /shots/<id>.png with this page's token; a paired device's cookie stands in for it.
// The image opens full size in a new tab.
customElements.define(
  "x-shot",
  class extends HTMLElement {
    static observedAttributes = ["shot", "label"];

    connectedCallback() {
      this.draw();
    }

    attributeChangedCallback() {
      if (this.isConnected) this.draw();
    }

    draw() {
      const shot = this.getAttribute("shot") ?? "";
      if (!/^[a-z0-9-]{1,64}$/.test(shot)) {
        this.replaceChildren();
        return;
      }
      const token = new URLSearchParams(location.search).get("token");
      const address = `shots/${shot}.png${token ? `?token=${encodeURIComponent(token)}` : ""}`;
      const image = document.createElement("img");
      image.src = address;
      image.alt = `Screenshot ${this.getAttribute("label") ?? ""} ${shot}`.replace(/\s+/g, " ").trim();
      image.loading = "lazy";
      image.decoding = "async";
      const link = document.createElement("a");
      link.href = address;
      link.target = "_blank";
      link.rel = "noopener";
      link.append(image);
      this.replaceChildren(link);
    }
  },
);
