function fromMedia(name, queries, valueOf) {
  const lists = queries.map((query) => matchMedia(query));
  return {
    name,
    read: () => valueOf(...lists.map((list) => list.matches)),
    watch(changed) {
      for (const list of lists) list.addEventListener("change", changed);
      return () => {
        for (const list of lists) list.removeEventListener("change", changed);
      };
    },
  };
}

function fromEvents(name, read, target, types) {
  return {
    name,
    read,
    watch(changed) {
      for (const type of types) target.addEventListener(type, changed);
      return () => {
        for (const type of types) target.removeEventListener(type, changed);
      };
    },
  };
}

function readingDirection() {
  return {
    name: "direction",
    read: () => (getComputedStyle(document.documentElement).direction === "rtl" ? "right_to_left" : "left_to_right"),
    watch(changed) {
      const observer = new MutationObserver(changed);
      observer.observe(document.documentElement, { attributes: true, attributeFilter: ["dir", "lang"] });
      return () => observer.disconnect();
    },
  };
}

function readAccent() {
  if (!CSS.supports("color", "AccentColor")) return "none";
  const probe = document.createElement("span");
  probe.style.cssText = "display: none; color: AccentColor";
  document.documentElement.append(probe);
  const channels = getComputedStyle(probe).color.match(/^rgba?\((\d+), (\d+), (\d+)/);
  probe.remove();
  if (!channels) return "none";
  return `#${channels
    .slice(1)
    .map((channel) => Number(channel).toString(16).padStart(2, "0"))
    .join("")}`;
}

// `font-size: medium` is the browser's default size whatever the root's is.
function hiddenProbe(width) {
  const probe = document.createElement("span");
  probe.style.cssText = `position: fixed; top: 0; left: 0; height: 0; overflow: hidden; visibility: hidden; pointer-events: none; font-size: medium; width: ${width}`;
  document.documentElement.append(probe);
  return probe;
}

function textScale() {
  return {
    name: "text_scale",
    read() {
      const browserDefault = hiddenProbe("1em");
      const scale = parseFloat(getComputedStyle(document.documentElement).fontSize) / parseFloat(getComputedStyle(browserDefault).fontSize);
      browserDefault.remove();
      return String(scale);
    },
    watch(changed) {
      // Each probe's width follows one of the two sizes, so either changing resizes one.
      const probes = [hiddenProbe("1rem"), hiddenProbe("1em")];
      const resizes = new ResizeObserver(changed);
      for (const probe of probes) resizes.observe(probe);
      const restyles = new MutationObserver(changed);
      restyles.observe(document.documentElement, { attributes: true, attributeFilter: ["style", "class"] });
      return () => {
        resizes.disconnect();
        restyles.disconnect();
        for (const probe of probes) probe.remove();
      };
    },
  };
}

function batteryPower() {
  // Plugged until the battery answers
  let charging = true;
  return {
    name: "power",
    read: () => (charging ? "plugged" : "battery"),
    watch(changed) {
      if (!navigator.getBattery) return () => {};
      let unwatch = () => {};
      let stopped = false;
      navigator
        .getBattery()
        .then((battery) => {
          if (stopped) return;
          const chargingChanged = () => {
            charging = battery.charging;
            changed();
          };
          battery.addEventListener("chargingchange", chargingChanged);
          unwatch = () => battery.removeEventListener("chargingchange", chargingChanged);
          chargingChanged();
        })
        .catch(() => {});
      return () => {
        stopped = true;
        unwatch();
      };
    },
  };
}

function pageLocale() {
  try {
    return new Intl.Locale(navigator.language);
  } catch {
    return null;
  }
}

function hourCycle() {
  const locale = pageLocale();
  const preferred = (locale?.getHourCycles?.() ?? locale?.hourCycles)?.[0];
  return { h11: "h12", h12: "h12", h23: "h23", h24: "h23" }[preferred] ?? "none";
}

const weekdaysFromMonday = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"];

function firstWeekday() {
  const locale = pageLocale();
  const mondayIsOne = (locale?.getWeekInfo?.() ?? locale?.weekInfo)?.firstDay;
  return weekdaysFromMonday[mondayIsOne - 1] ?? "none";
}

const pageSettings = [
  fromMedia("theme", ["(prefers-color-scheme: dark)"], (dark) => (dark ? "dark" : "light")),
  fromMedia("contrast", ["(prefers-contrast: more)", "(forced-colors: active)"], (more, forced) => (more || forced ? "high" : "normal")),
  fromMedia("reduced_motion", ["(prefers-reduced-motion: reduce)"], String),
  fromMedia("reduced_transparency", ["(prefers-reduced-transparency: reduce)"], String),
  textScale(),
  fromEvents("locale", () => navigator.language, globalThis, ["languagechange"]),
  fromEvents("hour_cycle", hourCycle, globalThis, ["languagechange"]),
  fromEvents("first_weekday", firstWeekday, globalThis, ["languagechange"]),
  readingDirection(),
  batteryPower(),
  fromEvents("window_focused", () => String(document.hasFocus()), globalThis, ["focus", "blur"]),
  // No event tells of a new accent alone.
  fromMedia("accent", ["(prefers-color-scheme: dark)", "(forced-colors: active)"], readAccent),
];

export function followPageVisibility(sink, onChanged = () => {}) {
  const shown = () => document.visibilityState === "visible";
  let reportedShown = shown();
  sink.pageShown(reportedShown);
  const visibilityChanged = () => {
    if (shown() === reportedShown) return;
    reportedShown = shown();
    sink.pageShown(reportedShown);
    onChanged();
  };
  document.addEventListener("visibilitychange", visibilityChanged);
  return () => document.removeEventListener("visibilitychange", visibilityChanged);
}

export function followPageEnvironment(sink, onChanged = () => {}) {
  const unwatches = [];
  for (const { name, read, watch } of pageSettings) {
    let reported = read();
    sink.setting(name, reported);
    unwatches.push(
      watch(() => {
        const now = read();
        if (now === reported) return;
        reported = now;
        sink.setting(name, now);
        onChanged();
      }),
    );
  }

  unwatches.push(followPageVisibility(sink, onChanged));

  return {
    stop() {
      for (const unwatch of unwatches) unwatch();
    },
  };
}
