const stub = new URL("./stub.mjs", import.meta.url).href;
export async function resolve(spec, ctx, next) {
  if (spec === "gpui-kit" || spec === "gpui-base" || spec === "herdr") return { url: `${stub}?${spec}`, shortCircuit: true };
  return next(spec, ctx);
}
