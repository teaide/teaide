import {
  SimpleBarChart,
  GroupedBarChart,
  StackedBarChart,
  LineChart,
  AreaChart,
  StackedAreaChart,
  ScatterChart,
  LollipopChart,
  DonutChart,
  PieChart,
  GaugeChart,
  MeterChart,
  RadarChart,
  HeatmapChart,
} from "@carbon/charts";

const series = (rows) => rows;
const keyed = (stacked) => () => ({ axes: { left: { mapsTo: "value", stacked }, bottom: { mapsTo: "key", scaleType: "labels" } } });
const grouped = () => ({ axes: { left: { mapsTo: "value" }, bottom: { mapsTo: "group", scaleType: "labels" } } });
const sum = (rows) => rows.reduce((total, row) => total + row.value, 0);

const kinds = {
  BarChart: { make: SimpleBarChart, data: series, options: grouped },
  GroupedBarChart: { make: GroupedBarChart, data: series, options: keyed(false) },
  StackedBarChart: { make: StackedBarChart, data: series, options: keyed(true) },
  LineChart: { make: LineChart, data: series, options: keyed(false) },
  AreaChart: { make: AreaChart, data: series, options: keyed(false) },
  StackedAreaChart: { make: StackedAreaChart, data: series, options: keyed(true) },
  ScatterChart: { make: ScatterChart, data: series, options: keyed(false) },
  LollipopChart: { make: LollipopChart, data: series, options: keyed(false) },
  DonutChart: { make: DonutChart, data: series, options: (title) => ({ donut: { center: { label: title } } }) },
  PieChart: { make: PieChart, data: series, options: () => ({}) },
  GaugeChart: {
    make: GaugeChart,
    data: (rows) => rows.slice(0, 2).map((row, index) => ({ group: index === 0 ? "value" : "delta", value: row.value })),
    options: () => ({ gauge: { type: "semi" } }),
  },
  MeterChart: {
    make: MeterChart,
    data: series,
    options: (_, rows) => (rows.length > 1 ? { meter: { proportional: { total: sum(rows), unit: "" } } } : {}),
  },
  RadarChart: { make: RadarChart, data: series, options: () => ({ radar: { axes: { angle: "key", value: "value" } } }) },
  HeatmapChart: {
    make: HeatmapChart,
    data: series,
    options: () => ({ axes: { bottom: { mapsTo: "key", scaleType: "labels" }, left: { mapsTo: "group", scaleType: "labels" } } }),
  },
};

const marked = (options, wired) => {
  const marks = wired.map(([tag, value, label]) => ({ axis: tag === "AtValue" ? "value" : "key", value, label }));
  if (!options.axes || marks.length === 0) return options;
  const axes = Object.fromEntries(
    Object.entries(options.axes).map(([side, axis]) => {
      const held = marks.filter((mark) => (axis.mapsTo === "value" ? mark.axis === "value" : mark.axis === "key"));
      return [side, held.length === 0 ? axis : { ...axis, thresholds: held.map((mark) => ({ value: mark.value, label: mark.label })) }];
    }),
  );
  return { ...options, axes };
};

const optionsOf = (spec, { title, rows, marks, look }) => ({
  title,
  theme: document.documentElement.dataset.theme,
  height: "16rem",
  resizable: true,
  animations: false,
  ...marked(spec.options(title, rows), marks), ...look,
});

export const create = (host, kind, title, rows, marks, look) => {
  const holder = document.createElement("div");
  host.append(holder);
  const spec = kinds[kind];
  const made = { chart: null, holder, spec, plot: { title, rows, marks, look }, sized: null };
  made.relook = () => made.chart?.model.setOptions(optionsOf(spec, made.plot));
  addEventListener("teaide-look", made.relook);
  const draw = () => {
    made.chart = new spec.make(holder, { data: spec.data(made.plot.rows), options: optionsOf(spec, made.plot) });
  };
  if (host.clientWidth > 0) draw();
  else {
    made.sized = new ResizeObserver(() => {
      if (host.clientWidth === 0) return;
      made.sized.disconnect();
      made.sized = null;
      draw();
    });
    made.sized.observe(host);
  }
  return made;
};

export const update = (made, title, rows, marks, look) => {
  made.plot = { title, rows, marks, look };
  if (!made.chart) return;
  made.chart.model.setOptions(optionsOf(made.spec, made.plot));
  made.chart.model.setData(made.spec.data(rows));
};

export const destroy = (made) => {
  removeEventListener("teaide-look", made.relook);
  made.sized?.disconnect();
  made.chart?.destroy();
  made.holder.remove();
};
