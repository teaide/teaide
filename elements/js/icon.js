import { getAttributes, toSVG } from "@carbon/icon-helpers";
import folder from "@carbon/icons/es/folder/16.js";
import document from "@carbon/icons/es/document/16.js";
import code from "@carbon/icons/es/code/16.js";
import chart from "@carbon/icons/es/chart--bar/16.js";
import user from "@carbon/icons/es/user/16.js";
import settings from "@carbon/icons/es/settings/16.js";
import warning from "@carbon/icons/es/warning/16.js";
import checkmark from "@carbon/icons/es/checkmark/16.js";
import information from "@carbon/icons/es/information/16.js";
import launch from "@carbon/icons/es/launch/16.js";
import add from "@carbon/icons/es/add/16.js";
import edit from "@carbon/icons/es/edit/16.js";
import trash from "@carbon/icons/es/trash-can/16.js";
import search from "@carbon/icons/es/search/16.js";
import time from "@carbon/icons/es/time/16.js";
import overflow from "@carbon/icons/es/overflow-menu--vertical/16.js";
import notification from "@carbon/icons/es/notification/20.js";
import bot from "@carbon/icons/es/bot/20.js";
import meter from "@carbon/icons/es/meter/20.js";
import connect from "@carbon/icons/es/connect/20.js";
import lost from "@carbon/icons/es/warning--alt/20.js";
import errorFilled from "@carbon/icons/es/error--filled/20.js";
import checkmarkFilled from "@carbon/icons/es/checkmark--filled/20.js";
import warningFilled from "@carbon/icons/es/warning--filled/20.js";
import informationFilled from "@carbon/icons/es/information--filled/20.js";

const icons = {
  folder,
  document,
  code,
  "chart--bar": chart,
  user,
  settings,
  warning,
  checkmark,
  information,
  launch,
  add,
  edit,
  "trash-can": trash,
  search,
  time,
  "overflow-menu--vertical": overflow,
  notification,
  bot,
  meter,
  connect,
  "warning--alt": lost,
  "error--filled": errorFilled,
  "checkmark--filled": checkmarkFilled,
  "warning--filled": warningFilled,
  "information--filled": informationFilled,
};

const unfilled = ({ fill, ...attrs }) => attrs;

export const draw = (host, name) => host.replaceChildren(toSVG({ ...icons[name], attrs: getAttributes(unfilled(icons[name].attrs)) }));
