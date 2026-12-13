import { context, propagation, trace, SpanKind } from "@opentelemetry/api";
import { W3CTraceContextPropagator } from "@opentelemetry/core";
import { OTLPTraceExporter } from "@opentelemetry/exporter-trace-otlp-http";
import { resourceFromAttributes } from "@opentelemetry/resources";
import { BatchSpanProcessor } from "@opentelemetry/sdk-trace-base";
import { WebTracerProvider } from "@opentelemetry/sdk-trace-web";

const slowRender = 50;
const slowElement = 8;

const install = (token) => {
  const provider = new WebTracerProvider({
    resource: resourceFromAttributes({ "service.name": "teaide-shell" }),
    spanProcessors: [
      new BatchSpanProcessor(new OTLPTraceExporter({ url: `/v1/traces?token=${encodeURIComponent(token)}` }), {
        scheduledDelayMillis: 2000,
      }),
    ],
  });
  provider.register({ propagator: new W3CTraceContextPropagator() });
  addEventListener("pagehide", () => provider.forceFlush());
  const tracer = trace.getTracer("teaide-shell");

  const painted = (arrived, parent) =>
    requestAnimationFrame(() =>
      setTimeout(() => {
        const done = performance.now();
        if (parent === undefined && done - arrived < slowRender) return;
        const within = parent === undefined ? context.active() : trace.setSpan(context.active(), parent);
        tracer.startSpan("ui.render", { startTime: arrived }, within).end(done);
      }, 0),
    );

  const pending = [];
  const answered = (message) => {
    const arrived = performance.now();
    const waiting = pending.splice(0);
    for (const span of waiting) {
      span.setAttribute("teaide.ws.reply_bytes", typeof message.data === "string" ? message.data.length : 0);
      span.end(arrived);
    }
    painted(arrived, waiting.at(-1));
  };
  const heard = new WeakSet();
  const send = WebSocket.prototype.send;
  WebSocket.prototype.send = function (data) {
    const frame = typeof data === "string" ? parsed(data) : undefined;
    if (frame === undefined || typeof frame.kind !== "string" || frame.kind === "log.since") return send.call(this, data);
    if (!heard.has(this)) {
      heard.add(this);
      this.addEventListener("message", answered);
    }
    const span = tracer.startSpan(`ws.command ${frame.kind}`, {
      kind: SpanKind.CLIENT,
      attributes: { "teaide.command": frame.kind, "teaide.ws.bytes": data.length },
    });
    const carrier = {};
    propagation.inject(trace.setSpan(context.active(), span), carrier);
    pending.push(span);
    return send.call(this, JSON.stringify({ ...frame, traceparent: carrier.traceparent }));
  };

  const define = customElements.define.bind(customElements);
  customElements.define = (name, constructor, options) => {
    if (!name.startsWith("x-")) return define(name, constructor, options);
    class Timed extends constructor {}
    for (const [property, descriptor] of Object.entries(Object.getOwnPropertyDescriptors(constructor.prototype)))
      if (typeof descriptor.set === "function")
        Object.defineProperty(Timed.prototype, property, {
          configurable: true,
          get() {
            return descriptor.get?.call(this);
          },
          set(value) {
            const began = performance.now();
            descriptor.set.call(this, value);
            const ended = performance.now();
            if (ended - began >= slowElement)
              tracer
                .startSpan("element.update", { startTime: began, attributes: { "teaide.element": name, "teaide.property": property } })
                .end(ended);
          },
        });
    return define(name, Timed, options);
  };

  try {
    new PerformanceObserver((list) => {
      for (const entry of list.getEntries())
        tracer
          .startSpan("ui.longtask", {
            startTime: entry.startTime,
            attributes: { "teaide.attribution": entry.attribution?.[0]?.name ?? "" },
          })
          .end(entry.startTime + entry.duration);
    }).observe({ type: "longtask", buffered: true });
  } catch (unsupported) {
    console.debug("teaide telemetry: no long-task timing here", unsupported);
  }
};

const parsed = (text) => {
  try {
    return JSON.parse(text);
  } catch {
    return undefined;
  }
};

try {
  const token = new URLSearchParams(location.search).get("token");
  if (token) install(token);
} catch (failure) {
  console.warn("teaide telemetry is off", failure);
}
