import { createEffect, createSignal } from "solid-js";

// Every change of viewer or visibility starts a new request.
export function postView(element) {
  const [post, setPost] = createSignal(null);
  let generation = 0;
  createEffect(() => {
    const item = post();
    element.textContent = item ? [item.body, item.memo].filter(Boolean).join(" / ") : "";
  });
  return async function refresh(load) {
    const request = ++generation;
    setPost(null);
    const next = await load();
    if (request === generation) setPost(next);
  };
}
