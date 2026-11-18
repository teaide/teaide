export const watch = (host, seen) => {
  const observer = new IntersectionObserver(
    (entries) => {
      if (entries.some((entry) => entry.isIntersecting)) {
        observer.disconnect();
        seen();
      }
    },
    { rootMargin: "0px" },
  );
  observer.observe(host);
  return observer;
};

export const stop = (observer) => observer.disconnect();
