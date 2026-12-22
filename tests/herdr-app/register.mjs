// node --import ./register.mjs: a Herdr app mod's own imports ("gpui-kit",
// "gpui-base", "herdr", which only the app's engine has) resolve to the
// stand-ins in stub.mjs, so a mod's logic runs under node.
import { register } from "node:module";
register("./hooks.mjs", import.meta.url);
