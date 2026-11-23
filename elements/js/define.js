// The custom elements written in OCaml (Melange): their properties, their lifecycle, and the events they emit. An
// element forgets the route Dartea cached on it for the last event it emitted (`$$aim`) before emitting again: the
// cached route skips the element's own handler when an ancestor's block also listens for that event (R-D51).
export const define = (name, properties, create) => {
  class Element extends HTMLElement {
    constructor() {
      super();
      this.$instance = create(this);
      this.$values = {};
      for (const property of properties) {
        if (Object.prototype.hasOwnProperty.call(this, property)) {
          const early = this[property];
          delete this[property];
          this[property] = early;
        }
      }
    }
    connectedCallback() {
      this.$instance.connected();
    }
    disconnectedCallback() {
      this.$instance.disconnected();
    }
    connectedMoveCallback() {}
  }
  for (const property of properties) {
    Object.defineProperty(Element.prototype, property, {
      get() {
        return this.$values[property];
      },
      set(value) {
        this.$values[property] = value;
        this.$instance[property](value);
      },
    });
  }
  customElements.define(name, Element);
};

export const emit = (host, name, detail) => {
  delete host.$$aim;
  host.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));
};
