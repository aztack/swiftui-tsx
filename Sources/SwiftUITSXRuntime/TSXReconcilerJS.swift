import Foundation

/// Zero-dependency JSX + Hooks + Microtask-Batched Delta-Op Reconciler (Protocol v1).
/// Host-agnostic: talks to Swift solely through globalThis.__tsxHost ({ open, commit, toast, close }).
public enum TSXReconcilerJS {
    public static let source: String = #"""
// SwiftUITSX Built-in Reactive TSX Runtime (Protocol v1)
// Zero-install JSX + Hooks + Microtask-Batched Delta-Op Reconciler

// MARK: - JSX Constructors
const FRAGMENT_TYPE = "__tsxFragment";
const SLOT_PROP_NAMES = new Set([
  "actions",
  "detail",
  "searchBarAccessory",
  "emptyView",
  "metadata",
  "target",
  "header",
  "footer",
  "accessory"
]);

function flattenChildren(raw, out) {
  for (let i = 0; i < raw.length; i++) {
    const c = raw[i];
    if (c === null || c === undefined || typeof c === "boolean") continue;
    if (Array.isArray(c)) {
      flattenChildren(c, out);
    } else if (typeof c === "string" || typeof c === "number") {
      out.push({ __isTSXElement: true, __isBttElement: true, type: "Text", props: { value: String(c) }, children: [] });
    } else if (c && (c.__isTSXElement || c.__isBttElement)) {
      out.push(c);
    }
  }
}

function createElement(type, rawProps, ...rawChildren) {
  const props = rawProps ? Object.assign({}, rawProps) : {};
  const children = [];
  if (rawChildren.length > 0) {
    flattenChildren(rawChildren, children);
  } else if (props.children !== undefined) {
    flattenChildren(Array.isArray(props.children) ? props.children : [props.children], children);
  }
  delete props.children;
  return {
    __isTSXElement: true,
    __isBttElement: true,
    type,
    props,
    key: props.key !== undefined ? String(props.key) : null,
    children
  };
}

function Fragment(props) {
  return createElement(FRAGMENT_TYPE, null, props && props.children);
}

function defineHostComponent(tagName) {
  const fn = (props, ...children) => createElement(tagName, props, ...children);
  fn.__hostTag = tagName;
  return fn;
}

// MARK: - Canvas Suite (General SwiftUI Primitives)
const VStack = defineHostComponent("VStack");
const HStack = defineHostComponent("HStack");
const ZStack = defineHostComponent("ZStack");
const ScrollView = defineHostComponent("ScrollView");
const Grid = defineHostComponent("Grid");
const Card = defineHostComponent("Card");
const Section = defineHostComponent("Section");
const Spacer = defineHostComponent("Spacer");
const Divider = defineHostComponent("Divider");
const Text = defineHostComponent("Text");
const Button = defineHostComponent("Button");
const TextField = defineHostComponent("TextField");
const TextArea = defineHostComponent("TextArea");
const Toggle = defineHostComponent("Toggle");
const Picker = defineHostComponent("Picker");
Picker.Item = defineHostComponent("Picker.Item");
const Slider = defineHostComponent("Slider");
const Image = defineHostComponent("Image");
const Badge = defineHostComponent("Badge");
const Progress = defineHostComponent("Progress");
const EmptyState = defineHostComponent("EmptyState");
const WebView = defineHostComponent("WebView");

// MARK: - Common macOS & OpenBTT Component Kit
const ShortcutBadge = defineHostComponent("ShortcutBadge");
const ShortcutRecorder = defineHostComponent("ShortcutRecorder");
const StatusBanner = defineHostComponent("StatusBanner");
const WaterfallBar = defineHostComponent("WaterfallBar");
const CodeBlock = defineHostComponent("CodeBlock");
const KeyValueList = defineHostComponent("KeyValueList");
const Tabs = defineHostComponent("Tabs");
Tabs.Item = defineHostComponent("Tabs.Item");
const SplitView = defineHostComponent("SplitView");
const StatCard = defineHostComponent("StatCard");
const SearchField = defineHostComponent("SearchField");
const SettingRow = defineHostComponent("SettingRow");
const DataTable = defineHostComponent("DataTable");
const Disclosure = defineHostComponent("Disclosure");
const TagList = defineHostComponent("TagList");

// MARK: - Palette Suite (Command-Palette / Raycast-Style Semantic Components)
const List = defineHostComponent("List");
List.Section = defineHostComponent("List.Section");
List.Item = defineHostComponent("List.Item");
List.Item.Detail = defineHostComponent("List.Item.Detail");
List.Item.Detail.Metadata = defineHostComponent("Detail.Metadata");
List.Item.Detail.Metadata.Label = defineHostComponent("Detail.Metadata.Label");
List.Item.Detail.Metadata.TagList = defineHostComponent("Detail.Metadata.TagList");
List.Item.Detail.Metadata.TagList.Item = defineHostComponent("Detail.Metadata.TagList.Item");
List.Item.Detail.Metadata.Link = defineHostComponent("Detail.Metadata.Link");
List.Item.Detail.Metadata.Separator = defineHostComponent("Detail.Metadata.Separator");
List.Dropdown = defineHostComponent("List.Dropdown");
List.Dropdown.Item = defineHostComponent("List.Dropdown.Item");
List.Dropdown.Section = defineHostComponent("List.Dropdown.Section");
List.EmptyView = defineHostComponent("List.EmptyView");

const Detail = defineHostComponent("Detail");
Detail.Metadata = defineHostComponent("Detail.Metadata");
Detail.Metadata.Label = defineHostComponent("Detail.Metadata.Label");
Detail.Metadata.TagList = defineHostComponent("Detail.Metadata.TagList");
Detail.Metadata.TagList.Item = defineHostComponent("Detail.Metadata.TagList.Item");
Detail.Metadata.Link = defineHostComponent("Detail.Metadata.Link");
Detail.Metadata.Separator = defineHostComponent("Detail.Metadata.Separator");

const Form = defineHostComponent("Form");
Form.TextField = defineHostComponent("Form.TextField");
Form.PasswordField = defineHostComponent("Form.PasswordField");
Form.TextArea = defineHostComponent("Form.TextArea");
Form.Checkbox = defineHostComponent("Form.Checkbox");
Form.Dropdown = defineHostComponent("Form.Dropdown");
Form.Dropdown.Item = defineHostComponent("Form.Dropdown.Item");
Form.DatePicker = defineHostComponent("Form.DatePicker");
Form.FilePicker = defineHostComponent("Form.FilePicker");
Form.TagPicker = defineHostComponent("Form.TagPicker");
Form.TagPicker.Item = defineHostComponent("Form.TagPicker.Item");
Form.Description = defineHostComponent("Form.Description");
Form.Separator = defineHostComponent("Form.Separator");

const ActionPanel = defineHostComponent("ActionPanel");
ActionPanel.Section = defineHostComponent("ActionPanel.Section");
ActionPanel.Submenu = defineHostComponent("ActionPanel.Submenu");

const Action = defineHostComponent("Action");
Action.CopyToClipboard = defineHostComponent("Action.CopyToClipboard");
Action.Paste = defineHostComponent("Action.Paste");
Action.OpenInBrowser = defineHostComponent("Action.OpenInBrowser");
Action.ShowInFinder = defineHostComponent("Action.ShowInFinder");
Action.OpenInEditor = defineHostComponent("Action.OpenInEditor");
Action.Push = defineHostComponent("Action.Push");
Action.SubmitForm = defineHostComponent("Action.SubmitForm");

const Icon = {
  AppWindow: "macwindow",
  ArrowCounterclockwise: "arrow.counterclockwise",
  ArrowRight: "arrow.right",
  Bolt: "bolt.fill",
  Book: "book.fill",
  Bookmark: "bookmark.fill",
  Calendar: "calendar",
  Checkmark: "checkmark.circle.fill",
  Clipboard: "doc.on.clipboard",
  Clock: "clock",
  Code: "chevron.left.forwardslash.chevron.right",
  CopyClipboard: "doc.on.doc",
  Document: "doc.text",
  Duplicate: "plus.square.on.square",
  Envelope: "envelope",
  ExclamationMark: "exclamationmark.triangle.fill",
  Eye: "eye",
  Finder: "folder",
  Gear: "gearshape",
  Globe: "globe",
  Image: "photo",
  Link: "link",
  List: "list.bullet",
  MagnifyingGlass: "magnifyingglass",
  Message: "bubble.left",
  Paintpalette: "paintpalette",
  Pencil: "pencil",
  Pin: "pin.fill",
  PinSlash: "pin.slash",
  Plus: "plus.circle",
  Sparkles: "sparkles",
  SquareAndArrowDown: "square.and.arrow.down",
  Star: "star.fill",
  Tag: "tag.fill",
  Terminal: "terminal",
  TextViewfinder: "text.viewfinder",
  Trash: "trash",
  TrashSlash: "trash.slash",
  Wand: "wand.and.stars"
};

const Color = {
  Blue: "#007AFF",
  Green: "#34C759",
  Orange: "#FF9500",
  Red: "#FF3B30",
  Purple: "#AF52DE",
  Pink: "#FF2D55",
  Yellow: "#FFCC00",
  Teal: "#5AC8FA",
  Indigo: "#5856D6",
  Secondary: "#8E8E93"
};

// MARK: - Host Function Bridge Helpers
function callHost(name, params) {
  if (globalThis.host && typeof globalThis.host.call === "function") {
    return globalThis.host.call(String(name), params || {});
  }
  return Promise.reject(new Error("Host bridge unavailable: globalThis.host.call is not configured"));
}

function callHostSync(name, params) {
  if (globalThis.host && typeof globalThis.host.callSync === "function") {
    return globalThis.host.callSync(String(name), params || {});
  }
  throw new Error("Host bridge unavailable: globalThis.host.callSync is not configured");
}

// MARK: - Lightweight Hooks & Microtask-Batched Delta Reconciler
const __activeSessions = Object.create(null);
let __currentRenderFiber = null;
let __currentHookIndex = 0;
let __currentSession = null;

function requireHookContext(hookName) {
  if (!__currentRenderFiber || !__currentSession) {
    throw new Error(hookName + "() must be called inside a rendered TSX component");
  }
}

function useState(initial) {
  requireHookContext("useState");
  const fiber = __currentRenderFiber;
  const session = __currentSession;
  const idx = __currentHookIndex++;
  if (idx >= fiber.hooks.length) {
    fiber.hooks.push({ value: typeof initial === "function" ? initial() : initial });
  }
  const slot = fiber.hooks[idx];
  const setState = (next) => {
    const resolved = typeof next === "function" ? next(slot.value) : next;
    if (Object.is(resolved, slot.value)) return;
    slot.value = resolved;
    session.scheduleRender();
  };
  return [slot.value, setState];
}

function useRef(initial) {
  requireHookContext("useRef");
  const fiber = __currentRenderFiber;
  const idx = __currentHookIndex++;
  if (idx >= fiber.hooks.length) {
    fiber.hooks.push({ current: initial });
  }
  return fiber.hooks[idx];
}

function depsChanged(prev, next) {
  if (!prev || !next) return true;
  if (prev.length !== next.length) return true;
  for (let i = 0; i < prev.length; i++) {
    if (!Object.is(prev[i], next[i])) return true;
  }
  return false;
}

function useMemo(factory, deps) {
  requireHookContext("useMemo");
  const fiber = __currentRenderFiber;
  const idx = __currentHookIndex++;
  const prev = fiber.hooks[idx];
  if (!prev || depsChanged(prev.deps, deps)) {
    const val = factory();
    fiber.hooks[idx] = { value: val, deps };
    return val;
  }
  return prev.value;
}

function useCallback(fn, deps) {
  return useMemo(() => fn, deps);
}

function useEffect(effectFn, deps) {
  requireHookContext("useEffect");
  const fiber = __currentRenderFiber;
  const session = __currentSession;
  const idx = __currentHookIndex++;
  const prev = fiber.hooks[idx];
  if (!prev || depsChanged(prev.deps, deps)) {
    const entry = prev || { cleanup: null, deps: null };
    entry.deps = deps;
    fiber.hooks[idx] = entry;
    session.pendingEffects.push({ entry, effectFn });
  }
}

function useNavigation() {
  requireHookContext("useNavigation");
  const session = __currentSession;
  return {
    push: (element) => session.pushElement(element),
    pop: () => session.popElement(),
    popToRoot: () => session.popToRoot()
  };
}

function findActiveSession(includeHeadless) {
  if (__currentSession && (includeHeadless || !__currentSession.headless)) {
    return __currentSession;
  }
  const ids = Object.keys(__activeSessions);
  for (let i = ids.length - 1; i >= 0; i--) {
    const cand = __activeSessions[ids[i]];
    if (cand && cand.mounted && (includeHeadless || !cand.headless)) {
      return cand;
    }
  }
  return null;
}

function showToast(opts) {
  const o = typeof opts === "string" ? { title: opts } : (opts || {});
  const targetSess = findActiveSession(false);
  const host = globalThis.__tsxHost;
  if (targetSess && host && typeof host.toast === "function") {
    try {
      host.toast(targetSess.sessionId, o);
      return true;
    } catch {}
  }
  const anySess = findActiveSession(true);
  if (anySess && anySess.headless) {
    anySess.toasts.push(o);
    return true;
  }
  return false;
}

function closeMainWindow(result) {
  const targetSess = findActiveSession(false);
  const host = globalThis.__tsxHost;
  if (targetSess && host && typeof host.close === "function") {
    try {
      host.close(targetSess.sessionId, result === undefined ? { ok: true } : result);
      return;
    } catch {}
  }
  const anySess = findActiveSession(true);
  if (anySess && anySess.headless) {
    anySess.closedResult = result === undefined ? { ok: true } : result;
  }
}

function shallowEqualJSON(a, b) {
  const ka = Object.keys(a);
  const kb = Object.keys(b);
  if (ka.length !== kb.length) return false;
  for (let i = 0; i < ka.length; i++) {
    const k = ka[i];
    if (a[k] !== b[k]) {
      if (typeof a[k] === "object" || typeof b[k] === "object") {
        if (JSON.stringify(a[k]) !== JSON.stringify(b[k])) return false;
      } else {
        return false;
      }
    }
  }
  return true;
}

function isElement(val) {
  return !!(val && (val.__isTSXElement || val.__isBttElement));
}

function createReactiveSession(rootElement, opts) {
  const o = opts || {};
  const sessionId = o.sessionId || ("ui-" + Date.now() + "-" + Math.floor(Math.random() * 1e6));
  const headless = !!o.headless;
  let nextNodeId = 1;

  const session = {
    sessionId,
    headless,
    mounted: true,
    pendingOps: [],
    pendingEffects: [],
    renderScheduled: false,
    handlers: Object.create(null),
    pushTargets: Object.create(null),
    navScreens: [],
    committedOpsHistory: [],
    storeNodes: Object.create(null),
    toasts: [],
    closedResult: undefined,

    allocId() { return nextNodeId++; },

    emit(op) {
      this.pendingOps.push(op);
      if (this.headless) {
        this.applyLocalOp(op);
      }
    },

    applyLocalOp(op) {
      this.committedOpsHistory.push(op);
      if (op.op === "create") {
        this.storeNodes[op.id] = {
          id: op.id,
          type: op.type,
          props: Object.assign({}, op.props),
          slots: Object.assign({}, op.slots),
          children: op.children.slice()
        };
      } else if (op.op === "updateProps" && this.storeNodes[op.id]) {
        const target = this.storeNodes[op.id].props;
        for (const k of Object.keys(op.props)) {
          if (op.props[k] === null) delete target[k];
          else target[k] = op.props[k];
        }
      } else if (op.op === "setSlot" && this.storeNodes[op.id]) {
        if (op.targetId == null) delete this.storeNodes[op.id].slots[op.slot];
        else this.storeNodes[op.id].slots[op.slot] = op.targetId;
      } else if (op.op === "setChildren" && this.storeNodes[op.id]) {
        this.storeNodes[op.id].children = op.children.slice();
      } else if (op.op === "remove") {
        delete this.storeNodes[op.id];
      }
    },

    extractPropsAndSlots(nodeId, rawProps) {
      const serialProps = {};
      const slotElements = {};
      const nodeHandlers = Object.create(null);
      delete this.pushTargets[nodeId];

      for (const key of Object.keys(rawProps || {})) {
        if (key === "key" || key === "children") continue;
        const val = rawProps[key];
        if (val === undefined) continue;
        if (typeof val === "function") {
          nodeHandlers[key] = val;
          serialProps["__has_" + key] = true;
        } else if (key === "target" && isElement(val)) {
          this.pushTargets[nodeId] = val;
          serialProps["__has_target"] = true;
        } else if (SLOT_PROP_NAMES.has(key) && isElement(val)) {
          slotElements[key] = val;
        } else {
          serialProps[key] = val;
        }
      }
      this.handlers[nodeId] = nodeHandlers;
      return { serialProps, slotElements };
    },

    unmountFiber(fiber) {
      if (!fiber) return;
      if (fiber.hooks) {
        for (const h of fiber.hooks) {
          if (h && typeof h.cleanup === "function") {
            try { h.cleanup(); } catch {}
            h.cleanup = null;
          }
        }
      }
      if (fiber.slotFibers) {
        for (const k of Object.keys(fiber.slotFibers)) {
          this.unmountFiber(fiber.slotFibers[k]);
        }
      }
      if (fiber.childFibers) {
        for (const cf of fiber.childFibers) {
          this.unmountFiber(cf);
        }
      }
      if (fiber.renderedFiber) {
        this.unmountFiber(fiber.renderedFiber);
      }
      if (fiber.hostId != null) {
        delete this.handlers[fiber.hostId];
        delete this.pushTargets[fiber.hostId];
        this.emit({ op: "remove", id: fiber.hostId });
      }
    },

    reconcile(prevFiber, element) {
      if (!isElement(element)) {
        if (prevFiber) this.unmountFiber(prevFiber);
        return null;
      }

      const type = element.type;

      if (type === FRAGMENT_TYPE || type === "__bttFragment" || type === Fragment) {
        const fragFiber = (prevFiber && prevFiber.kind === "fragment")
          ? prevFiber
          : (prevFiber ? (this.unmountFiber(prevFiber), { kind: "fragment", childFibers: [] }) : { kind: "fragment", childFibers: [] });
        const nextChildren = this.reconcileChildren(fragFiber.childFibers, element.children);
        fragFiber.childFibers = nextChildren;
        fragFiber.hostIds = nextChildren.flatMap((c) => c ? (c.hostIds || (c.hostId != null ? [c.hostId] : [])) : []);
        return fragFiber;
      }

      if (typeof type === "function" && !type.__hostTag) {
        let compFiber;
        if (prevFiber && prevFiber.kind === "component" && prevFiber.fn === type && prevFiber.key === element.key) {
          compFiber = prevFiber;
        } else {
          if (prevFiber) this.unmountFiber(prevFiber);
          compFiber = { kind: "component", fn: type, key: element.key, hooks: [], renderedFiber: null };
        }
        const prevRender = __currentRenderFiber;
        const prevIdx = __currentHookIndex;
        const prevSess = __currentSession;
        __currentRenderFiber = compFiber;
        __currentHookIndex = 0;
        __currentSession = this;
        let renderedEl;
        try {
          const propsWithChildren = Object.assign({}, element.props, element.children.length ? { children: element.children } : {});
          renderedEl = type(propsWithChildren);
        } finally {
          __currentRenderFiber = prevRender;
          __currentHookIndex = prevIdx;
          __currentSession = prevSess;
        }
        compFiber.renderedFiber = this.reconcile(compFiber.renderedFiber, renderedEl);
        compFiber.hostId = compFiber.renderedFiber ? compFiber.renderedFiber.hostId : null;
        compFiber.hostIds = compFiber.renderedFiber
          ? (compFiber.renderedFiber.hostIds || (compFiber.renderedFiber.hostId != null ? [compFiber.renderedFiber.hostId] : []))
          : [];
        return compFiber;
      }

      const hostType = typeof type === "string" ? type : String(type.__hostTag || "Unknown");
      const canReuse = prevFiber && prevFiber.kind === "host" && prevFiber.hostType === hostType && prevFiber.key === element.key;
      const nodeId = canReuse ? prevFiber.hostId : this.allocId();
      if (prevFiber && !canReuse) {
        this.unmountFiber(prevFiber);
      }

      const { serialProps, slotElements } = this.extractPropsAndSlots(nodeId, element.props);

      if (!canReuse) {
        const slotFibers = Object.create(null);
        const slotsMap = {};
        for (const sName of Object.keys(slotElements)) {
          const sf = this.reconcile(null, slotElements[sName]);
          if (sf && sf.hostId != null) {
            slotFibers[sName] = sf;
            slotsMap[sName] = sf.hostId;
          }
        }
        const childFibers = this.reconcileChildren([], element.children);
        const childIds = childFibers.flatMap((c) => c ? (c.hostIds || (c.hostId != null ? [c.hostId] : [])) : []);
        this.emit({ op: "create", id: nodeId, type: hostType, props: serialProps, slots: slotsMap, children: childIds });
        return {
          kind: "host",
          hostType,
          key: element.key,
          hostId: nodeId,
          hostIds: [nodeId],
          serialProps,
          slotFibers,
          slotsMap,
          childFibers,
          childIds
        };
      }

      if (!shallowEqualJSON(prevFiber.serialProps, serialProps)) {
        const diff = {};
        for (const k of Object.keys(prevFiber.serialProps)) {
          if (!(k in serialProps)) diff[k] = null;
        }
        for (const k of Object.keys(serialProps)) {
          if (JSON.stringify(prevFiber.serialProps[k]) !== JSON.stringify(serialProps[k])) {
            diff[k] = serialProps[k];
          }
        }
        if (Object.keys(diff).length > 0) {
          this.emit({ op: "updateProps", id: nodeId, props: diff });
        }
        prevFiber.serialProps = serialProps;
      }

      const allSlotKeys = new Set([...Object.keys(prevFiber.slotFibers), ...Object.keys(slotElements)]);
      for (const sName of allSlotKeys) {
        const nextEl = slotElements[sName] || null;
        const nextSf = this.reconcile(prevFiber.slotFibers[sName] || null, nextEl);
        const nextTargetId = (nextSf && nextSf.hostId != null) ? nextSf.hostId : null;
        const prevTargetId = prevFiber.slotsMap[sName] ?? null;
        if (nextSf) prevFiber.slotFibers[sName] = nextSf;
        else delete prevFiber.slotFibers[sName];
        if (nextTargetId !== prevTargetId) {
          if (nextTargetId == null) delete prevFiber.slotsMap[sName];
          else prevFiber.slotsMap[sName] = nextTargetId;
          this.emit({ op: "setSlot", id: nodeId, slot: sName, targetId: nextTargetId });
        }
      }

      const nextChildFibers = this.reconcileChildren(prevFiber.childFibers, element.children);
      const nextChildIds = nextChildFibers.flatMap((c) => c ? (c.hostIds || (c.hostId != null ? [c.hostId] : [])) : []);
      let childrenChanged = nextChildIds.length !== prevFiber.childIds.length;
      if (!childrenChanged) {
        for (let i = 0; i < nextChildIds.length; i++) {
          if (nextChildIds[i] !== prevFiber.childIds[i]) { childrenChanged = true; break; }
        }
      }
      prevFiber.childFibers = nextChildFibers;
      if (childrenChanged) {
        prevFiber.childIds = nextChildIds;
        this.emit({ op: "setChildren", id: nodeId, children: nextChildIds });
      }
      return prevFiber;
    },

    reconcileChildren(prevFibers, nextElements) {
      const keyedPrev = Object.create(null);
      const unkeyedPrev = [];
      for (let i = 0; i < prevFibers.length; i++) {
        const pf = prevFibers[i];
        if (!pf) continue;
        if (pf.key != null) keyedPrev[pf.key] = pf;
        else unkeyedPrev.push(pf);
      }

      const used = new Set();
      let unkeyedIdx = 0;
      const result = [];
      for (let i = 0; i < nextElements.length; i++) {
        const el = nextElements[i];
        let matched = null;
        if (el.key != null && keyedPrev[el.key]) {
          matched = keyedPrev[el.key];
          used.add(matched);
        } else if (el.key == null && unkeyedIdx < unkeyedPrev.length) {
          matched = unkeyedPrev[unkeyedIdx++];
          used.add(matched);
        }
        result.push(this.reconcile(matched, el));
      }
      for (const pf of prevFibers) {
        if (pf && !used.has(pf)) {
          this.unmountFiber(pf);
        }
      }
      return result;
    },

    renderTopScreen(pushOpMode) {
      if (!this.mounted || this.navScreens.length === 0) return;
      const screen = this.navScreens[this.navScreens.length - 1];
      const prevRootId = screen.fiber ? screen.fiber.hostId : null;
      screen.fiber = this.reconcile(screen.fiber, screen.element);
      const nextRootId = screen.fiber ? screen.fiber.hostId : null;
      if (pushOpMode === "push" && nextRootId != null) {
        this.emit({ op: "pushRoot", rootId: nextRootId });
      } else if (nextRootId !== prevRootId) {
        this.emit({ op: "setRoot", rootId: nextRootId });
      }
    },

    flushEffects() {
      const effects = this.pendingEffects.splice(0);
      for (const item of effects) {
        if (typeof item.entry.cleanup === "function") {
          try { item.entry.cleanup(); } catch {}
          item.entry.cleanup = null;
        }
        try {
          const cleanup = item.effectFn();
          if (typeof cleanup === "function") {
            item.entry.cleanup = cleanup;
          }
        } catch (err) {
          if (globalThis.console && globalThis.console.error) {
            globalThis.console.error("useEffect error:", err && err.message ? err.message : String(err));
          }
        }
      }
    },

    flushOps() {
      if (this.pendingOps.length === 0) return;
      const ops = this.pendingOps.splice(0);
      const host = globalThis.__tsxHost;
      if (!this.headless && host && typeof host.commit === "function") {
        host.commit(this.sessionId, ops);
      }
    },

    scheduleRender() {
      if (!this.mounted || this.renderScheduled) return;
      this.renderScheduled = true;
      Promise.resolve().then(() => {
        this.renderScheduled = false;
        if (!this.mounted) return;
        this.renderTopScreen("update");
        this.flushOps();
        this.flushEffects();
      });
    },

    pushElement(element) {
      if (!this.mounted || !element) return;
      this.navScreens.push({ element, fiber: null });
      this.renderTopScreen("push");
      this.flushOps();
      this.flushEffects();
    },

    popElement() {
      if (!this.mounted || this.navScreens.length <= 1) return;
      const top = this.navScreens.pop();
      this.unmountFiber(top.fiber);
      this.emit({ op: "popRoot" });
      this.flushOps();
    },

    popToRoot() {
      if (!this.mounted || this.navScreens.length <= 1) return;
      while (this.navScreens.length > 1) {
        const top = this.navScreens.pop();
        this.unmountFiber(top.fiber);
      }
      this.emit({ op: "popToRoot" });
      this.flushOps();
    },

    dispatchEvent(nodeId, eventName, payload) {
      if (!this.mounted) return;
      if (eventName === "onUnmount") {
        this.unmountAll();
        return;
      }
      if (eventName === "onPop") {
        if (this.navScreens.length > 1) {
          const top = this.navScreens.pop();
          this.unmountFiber(top.fiber);
          this.flushOps();
        }
        return;
      }
      if (eventName === "onPush" && this.pushTargets[nodeId]) {
        this.pushElement(this.pushTargets[nodeId]);
        return;
      }
      const map = this.handlers[nodeId];
      if (!map) return;
      const fn = (typeof map[eventName] === "function")
        ? map[eventName]
        : (eventName === "onClick" && typeof map["onPress"] === "function" ? map["onPress"] : null);
      if (typeof fn !== "function") return;
      const p = payload || {};
      try {
        if (eventName === "onSearchTextChange") fn(String(p.text ?? ""));
        else if (eventName === "onSelectionChange") {
          const ids = Array.isArray(p.selectedIds) ? p.selectedIds : (p.id != null ? [p.id] : []);
          fn(p.id !== undefined ? p.id : null, ids);
        }
        else if (eventName === "onChange") fn(p.value);
        else if (eventName === "onSubmit") {
          if (p.values !== undefined) fn(p.values);
          else if (p.value !== undefined) fn(p.value);
          else fn({});
        }
        else fn(p);
      } catch (err) {
        if (globalThis.console && globalThis.console.error) {
          globalThis.console.error("UI event error (" + eventName + "):", err && err.message ? err.message : String(err));
        }
      }
      this.scheduleRender();
    },

    unmountAll() {
      if (!this.mounted) return;
      this.mounted = false;
      while (this.navScreens.length > 0) {
        const s = this.navScreens.pop();
        this.unmountFiber(s.fiber);
      }
      this.pendingOps = [];
      delete __activeSessions[this.sessionId];
    }
  };

  __activeSessions[sessionId] = session;
  session.navScreens.push({ element: rootElement, fiber: null });
  session.renderTopScreen("push");
  return session;
}

async function render(element, opts) {
  const o = opts || {};
  const t0 = Date.now();
  const session = createReactiveSession(element, { headless: false, sessionId: o.sessionId });
  const initialOps = session.pendingOps.splice(0);
  const firstRenderMs = Math.max(0, Date.now() - t0);
  const nodeCountsByType = {};
  for (let i = 0; i < initialOps.length; i++) {
    const op = initialOps[i];
    if (op && op.op === "create" && op.type) {
      nodeCountsByType[op.type] = (nodeCountsByType[op.type] || 0) + 1;
    }
  }
  let initialPayloadBytes = 0;
  try { initialPayloadBytes = JSON.stringify(initialOps).length; } catch {}

  const host = globalThis.__tsxHost;
  if (host && typeof host.onPerfRender === "function") {
    host.onPerfRender({
      firstRenderMs,
      initialOpsCount: initialOps.length,
      initialPayloadBytes,
      nodeCountsByType
    });
  }
  const defaultTitle = (host && typeof host.defaultTitle === "function") ? host.defaultTitle() : "SwiftUITSX";
  const title = o.title || defaultTitle || "SwiftUITSX";
  if (!host || typeof host.open !== "function") {
    session.unmountAll();
    throw new Error("TSX host transport unavailable: globalThis.__tsxHost.open is not configured");
  }
  try {
    const openPromise = host.open({
      protocolVersion: 1,
      sessionId: session.sessionId,
      title: String(title),
      embedInLauncher: o.embedInLauncher !== false,
      initialOps,
      perfMeta: { firstRenderMs, initialOpsCount: initialOps.length, initialPayloadBytes }
    });
    session.flushEffects();
    session.flushOps();
    const res = await openPromise;
    session.unmountAll();
    return res || { ok: true };
  } catch (err) {
    session.unmountAll();
    throw err;
  }
}

globalThis.__tsxJSX = createElement;
globalThis.__tsxFragment = Fragment;
globalThis.__tsxDispatchUIEvent = function(sessionId, nodeId, eventName, payload) {
  const s = __activeSessions[sessionId];
  if (s) s.dispatchEvent(nodeId, eventName, payload);
};
globalThis.__tsxCreateHeadlessSession = function(element) {
  const t0 = Date.now();
  const session = createReactiveSession(element, { headless: true });
  session.flushOps();
  session.flushEffects();
  const mountMs = Math.max(0, Date.now() - t0);
  const nodeCountsByType = {};
  for (const op of session.committedOpsHistory) {
    if (op && op.op === "create" && op.type) {
      nodeCountsByType[op.type] = (nodeCountsByType[op.type] || 0) + 1;
    }
  }
  let payloadBytes = 0;
  try { payloadBytes = JSON.stringify(session.committedOpsHistory).length; } catch {}
  session.stats = {
    mountMs,
    opsCount: session.committedOpsHistory.length,
    payloadBytes,
    nodeCountsByType,
    lastDeltaOps: 0,
    lastDeltaMs: 0
  };
  return session;
};
globalThis.__tsxAutoMountIfExported = async function(mod, exps, params) {
  const candidate = (exps && typeof exps.default === "function")
    ? exps.default
    : (mod && mod.exports && typeof mod.exports.default === "function")
      ? mod.exports.default
      : (mod && typeof mod.exports === "function" ? mod.exports : null);
  if (!candidate) return undefined;
  return await render(createElement(candidate, { params: params || {}, props: params || {} }));
};

module.exports = {
  // Core JSX & Hooks
  createElement,
  Fragment,
  defineHostComponent,
  useState,
  useEffect,
  useMemo,
  useRef,
  useCallback,
  useNavigation,
  callHost,
  callHostSync,
  showToast,
  closeMainWindow,
  closeWindow: closeMainWindow,
  render,
  createReactiveSession,
  // Canvas Suite (General SwiftUI Primitives)
  VStack,
  HStack,
  ZStack,
  ScrollView,
  Grid,
  Card,
  Section,
  Spacer,
  Divider,
  Text,
  Button,
  TextField,
  TextArea,
  Toggle,
  Picker,
  Slider,
  Image,
  Badge,
  Progress,
  EmptyState,
  WebView,
  // Common macOS & OpenBTT Component Kit
  ShortcutBadge,
  ShortcutRecorder,
  StatusBanner,
  WaterfallBar,
  CodeBlock,
  KeyValueList,
  Tabs,
  SplitView,
  StatCard,
  SearchField,
  SettingRow,
  DataTable,
  Disclosure,
  TagList,
  // Palette Suite (Command-Palette Semantic Components)
  List,
  Detail,
  Form,
  ActionPanel,
  Action,
  Icon,
  Color
};
"""#
}
