import { getAttributes, toSVG } from "@carbon/icon-helpers";
import folder from "@carbon/icons/es/folder/16.js";
import document from "@carbon/icons/es/document/16.js";
import code from "@carbon/icons/es/code/16.js";
import chartBar from "@carbon/icons/es/chart--bar/16.js";
import user from "@carbon/icons/es/user/16.js";
import settings from "@carbon/icons/es/settings/16.js";
import warning from "@carbon/icons/es/warning/16.js";
import checkmark from "@carbon/icons/es/checkmark/16.js";
import information from "@carbon/icons/es/information/16.js";
import circleFilled from "@carbon/icons/es/circle--filled/16.js";
import launch from "@carbon/icons/es/launch/16.js";
import add from "@carbon/icons/es/add/16.js";
import edit from "@carbon/icons/es/edit/16.js";
import trashCan from "@carbon/icons/es/trash-can/16.js";
import search from "@carbon/icons/es/search/16.js";
import time from "@carbon/icons/es/time/16.js";
import subtractAlt from "@carbon/icons/es/subtract--alt/16.js";
import circleDash from "@carbon/icons/es/circle-dash/16.js";
import overflowMenuVertical from "@carbon/icons/es/overflow-menu--vertical/16.js";
import inProgress from "@carbon/icons/es/in-progress/16.js";
import pendingFilled from "@carbon/icons/es/pending--filled/16.js";
import checkmarkFilled from "@carbon/icons/es/checkmark--filled/16.js";
import warningAltFilled from "@carbon/icons/es/warning--alt--filled/16.js";
import errorFilled from "@carbon/icons/es/error--filled/16.js";
import flag from "@carbon/icons/es/flag/16.js";
import arrowRight from "@carbon/icons/es/arrow--right/16.js";
import view from "@carbon/icons/es/view/16.js";
import editOff from "@carbon/icons/es/edit--off/16.js";
import locked from "@carbon/icons/es/locked/16.js";
import documentView from "@carbon/icons/es/document--view/16.js";
import renew from "@carbon/icons/es/renew/16.js";
import stopFilled from "@carbon/icons/es/stop--filled/16.js";
import branch from "@carbon/icons/es/branch/16.js";
import plug from "@carbon/icons/es/plug/16.js";
import notification20 from "@carbon/icons/es/notification/20.js";
import task20 from "@carbon/icons/es/task/20.js";
import add20 from "@carbon/icons/es/add/20.js";
import mobile20 from "@carbon/icons/es/mobile/20.js";
import arrowLeft from "@carbon/icons/es/arrow--left/16.js";
import rule16 from "@carbon/icons/es/rule/16.js";
import chat16 from "@carbon/icons/es/chat/16.js";
import bot20 from "@carbon/icons/es/bot/20.js";
import meter20 from "@carbon/icons/es/meter/20.js";
import connect20 from "@carbon/icons/es/connect/20.js";
import errorOutline20 from "@carbon/icons/es/error--outline/20.js";
import warningAlt20 from "@carbon/icons/es/warning--alt/20.js";
import search20 from "@carbon/icons/es/search/20.js";
import checkbox16 from "@carbon/icons/es/checkbox/16.js";
import checkboxChecked16 from "@carbon/icons/es/checkbox--checked/16.js";
import errorFilled20 from "@carbon/icons/es/error--filled/20.js";
import checkmarkFilled20 from "@carbon/icons/es/checkmark--filled/20.js";
import warningFilled20 from "@carbon/icons/es/warning--filled/20.js";
import informationFilled20 from "@carbon/icons/es/information--filled/20.js";
import recentlyViewed from "@carbon/icons/es/recently-viewed/16.js";
import pinFilled from "@carbon/icons/es/pin--filled/16.js";
import recentlyViewed20 from "@carbon/icons/es/recently-viewed/20.js";

const icons = {
  "folder": folder,
  "document": document,
  "code": code,
  "chart--bar": chartBar,
  "user": user,
  "settings": settings,
  "warning": warning,
  "checkmark": checkmark,
  "information": information,
  "circle--filled": circleFilled,
  "launch": launch,
  "add": add,
  "edit": edit,
  "trash-can": trashCan,
  "search": search,
  "time": time,
  "subtract--alt": subtractAlt,
  "circle-dash": circleDash,
  "overflow-menu--vertical": overflowMenuVertical,
  "in-progress": inProgress,
  "pending--filled": pendingFilled,
  "checkmark--filled": checkmarkFilled,
  "warning--alt--filled": warningAltFilled,
  "error--filled": errorFilled,
  "flag": flag,
  "arrow--right": arrowRight,
  "view": view,
  "edit--off": editOff,
  "locked": locked,
  "document--view": documentView,
  "renew": renew,
  "stop--filled": stopFilled,
  "branch": branch,
  "plug": plug,
  "notification/20": notification20,
  "task/20": task20,
  "add/20": add20,
  "mobile/20": mobile20,
  "arrow--left": arrowLeft,
  "rule": rule16,
  "chat": chat16,
  "bot/20": bot20,
  "meter/20": meter20,
  "connect/20": connect20,
  "error--outline/20": errorOutline20,
  "warning--alt/20": warningAlt20,
  "search/20": search20,
  "checkbox": checkbox16,
  "checkbox--checked": checkboxChecked16,
  "error--filled/20": errorFilled20,
  "checkmark--filled/20": checkmarkFilled20,
  "warning--filled/20": warningFilled20,
  "information--filled/20": informationFilled20,
  "recently-viewed": recentlyViewed,
  "pin--filled": pinFilled,
  "recently-viewed/20": recentlyViewed20,
};

const unfilled = ({ fill, ...attrs }) => attrs;

export const draw = (host, name) => host.replaceChildren(toSVG({ ...icons[name], attrs: getAttributes(unfilled(icons[name].attrs)) }));
