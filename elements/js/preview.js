import { getAttributes, toSVG } from "@carbon/icon-helpers";
import arrowLeft from "@carbon/icons/es/arrow--left/16.js";
import arrowRight from "@carbon/icons/es/arrow--right/16.js";
import renew from "@carbon/icons/es/renew/16.js";
import launchGlyph from "@carbon/icons/es/launch/16.js";

const button = (command, label, glyph, pressed) => {
  const node = document.createElement("cds-button");
  node.setAttribute("kind", "ghost");
  node.setAttribute("size", "sm");
  node.setAttribute("tooltip-text", label);
  node.setAttribute("tooltip-position", "bottom");
  node.setAttribute("data-command", command);
  node.setAttribute("disabled", "");
  node.append(toSVG({ ...glyph, attrs: { ...getAttributes(glyph.attrs), slot: "icon" } }));
  node.addEventListener("click", () => pressed(command));
  return node;
};

export const create = (host, pressed, entered, loaded) => {
  const buttons = {
    back: button("back", "Back", arrowLeft, pressed),
    forward: button("forward", "Forward", arrowRight, pressed),
    reload: button("reload", "Reload", renew, pressed),
    launch: button("launch", "Open in the browser", launchGlyph, pressed),
  };
  const address = document.createElement("cds-text-input");
  address.setAttribute("size", "sm");
  address.setAttribute("label-text", "Address");
  address.setAttribute("hide-label", "");
  address.setAttribute("placeholder", "http://localhost:3000");
  address.className = "w-preview-address";
  address.addEventListener("keydown", (event) => {
    if (event.key === "Enter") entered(address.value ?? "");
  });
  const bar = document.createElement("div");
  bar.className = "w-preview-bar";
  bar.append(buttons.back, buttons.forward, buttons.reload, address, buttons.launch);
  const notice = document.createElement("cds-inline-notification");
  notice.setAttribute("kind", "warning");
  notice.setAttribute("low-contrast", "");
  notice.setAttribute("hide-close-button", "");
  notice.setAttribute("title", "Not a local page");
  notice.hidden = true;
  const frame = document.createElement("iframe");
  frame.className = "w-preview-frame";
  frame.setAttribute("sandbox", "allow-scripts allow-same-origin allow-forms allow-popups allow-modals");
  frame.setAttribute("referrerpolicy", "no-referrer");
  frame.hidden = true;
  frame.addEventListener("load", () => loaded(history.length));
  host.append(bar, notice, frame);
  return { host, buttons, address, notice, frame };
};

export const frame = (view, url, title) => {
  view.notice.hidden = true;
  view.frame.hidden = false;
  view.frame.title = title;
  view.address.value = url;
  view.frame.src = url;
};

export const refuse = (view, written) => {
  view.notice.setAttribute("subtitle", `${written} is not shown: the preview opens http://localhost:PORT and http://127.0.0.1:PORT pages only.`);
  view.notice.hidden = false;
  view.frame.hidden = true;
  view.address.value = written;
};

export const reload = (view, url) => {
  if (view.frame.contentWindow) view.frame.contentWindow.location.replace(url);
  else view.frame.src = url;
};

export const back = () => history.back();
export const forward = () => history.forward();
export const launch = (url) => window.open(url, "_blank", "noopener,noreferrer");
export const allow = (view, command, state) => view.buttons[command].toggleAttribute("disabled", state === "disabled");
export const destroy = (view) => view.host.replaceChildren();
export const origin = () => location.origin;
export const depth = () => history.length;
