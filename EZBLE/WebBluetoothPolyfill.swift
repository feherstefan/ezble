/// JavaScript injected into every page before its own scripts run. It defines
/// `navigator.bluetooth` (the Web Bluetooth API) and forwards each call to
/// `WebBluetoothBridge` through the `ezble` message handler.
///
/// It also exposes `window.EZBLE` for pages that want to know they run in EZ BLE:
///   EZBLE.app, EZBLE.bridge      versions (null until the handshake answers)
///   EZBLE.ready                  a promise that resolves once the versions are known
///   EZBLE.onLog(fn) → unsubscribe  native Bluetooth log entries ({ev, t, ...}), with backlog
///   EZBLE.logs()                 entries received so far
enum WebBluetoothPolyfill {
    static let source = #"""
(function () {
  'use strict';
  // __ezbleTestHandler: a simulated trainer, injected only by debug builds launched with -replay.
  const handler = window.__ezbleTestHandler ||
    (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.ezble);
  if (window.__ezble || !handler) return;

  const BASE = '-0000-1000-8000-00805f9b34fb';
  const NAMES = {
    generic_access: 0x1800, generic_attribute: 0x1801, device_information: 0x180a, heart_rate: 0x180d,
    battery_service: 0x180f, running_speed_and_cadence: 0x1814, cycling_speed_and_cadence: 0x1816,
    cycling_power: 0x1818, fitness_machine: 0x1826,
    gap_device_name: 0x2a00, device_name: 0x2a00, battery_level: 0x2a19, model_number_string: 0x2a24,
    serial_number_string: 0x2a25, firmware_revision_string: 0x2a26, manufacturer_name_string: 0x2a29,
    heart_rate_measurement: 0x2a37, body_sensor_location: 0x2a38, csc_measurement: 0x2a5b,
    cycling_power_measurement: 0x2a63, cycling_power_feature: 0x2a65, cycling_power_control_point: 0x2a66,
    fitness_machine_feature: 0x2acc, indoor_bike_data: 0x2ad2, fitness_machine_control_point: 0x2ad9,
    fitness_machine_status: 0x2ada
  };

  function canonicalUUID(alias) { return (alias >>> 0).toString(16).padStart(8, '0') + BASE; }
  function resolveUUID(name) {
    if (typeof name === 'number') return canonicalUUID(name);
    const s = String(name).toLowerCase();
    if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(s)) return s;
    if (/^[0-9a-f]{4}$/.test(s) || /^[0-9a-f]{8}$/.test(s)) return canonicalUUID(parseInt(s, 16));
    if (Object.prototype.hasOwnProperty.call(NAMES, s)) return canonicalUUID(NAMES[s]);
    throw new TypeError('Invalid Bluetooth UUID: ' + name);
  }

  function toError(err) {
    const text = String((err && err.message) || err || 'Unknown error');
    const m = /^([A-Za-z]+Error): ([\s\S]*)$/.exec(text);
    if (m && m[1] === 'TypeError') return new TypeError(m[2]);
    return m ? new DOMException(m[2], m[1]) : new DOMException(text, 'NetworkError');
  }
  function call(cmd, args) {
    let p;
    try { p = handler.postMessage(Object.assign({ cmd: cmd }, args || {})); }
    catch (e) { return Promise.reject(toError(e)); }
    return Promise.resolve(p).catch(function (e) { throw toError(e); });
  }

  // BLE-12: values are copied at call time.
  function toBase64(value) {
    let bytes;
    if (value instanceof ArrayBuffer) bytes = new Uint8Array(value);
    else if (ArrayBuffer.isView(value)) bytes = new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
    else throw new TypeError('Value must be an ArrayBuffer or ArrayBufferView.');
    let s = '';
    for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
    return btoa(s);
  }
  // BLE-02: a fresh DataView over a fresh ArrayBuffer, from this page's realm.
  function hexOf(value) {
    if (typeof value === 'string') return value;
    var bytes;
    if (value instanceof ArrayBuffer) bytes = new Uint8Array(value);
    else if (ArrayBuffer.isView(value)) bytes = new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
    else if (Array.isArray(value)) bytes = value;
    else throw new TypeError('A value must be bytes or a hex string.');
    return Array.prototype.map.call(bytes, function (b) { return ('0' + (b & 255).toString(16)).slice(-2); }).join(' ');
  }
  function toDataView(b64) {
    const bin = atob(b64 || '');
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    return new DataView(bytes.buffer);
  }
  function fire(target, type) {
    const e = new Event(type, { bubbles: true });
    target.dispatchEvent(e);
    const h = target['on' + type];
    if (typeof h === 'function') {
      try { h.call(target, e); } catch (err) { setTimeout(function () { throw err; }); }
    }
  }

  const devices = new Map();
  const services = new Map();
  const characteristics = new Map();

  class BluetoothRemoteGATTCharacteristic extends EventTarget {
    constructor(service, c) {
      super();
      this.service = service;
      this.uuid = c.uuid;
      this.properties = Object.freeze(Object.assign({}, c.properties));
      this.value = null;
      this.oncharacteristicvaluechanged = null;
      this._id = c.id;
    }
    _args(extra) { return Object.assign({ device: this.service.device.id, characteristic: this._id }, extra || {}); }
    readValue() {
      return call('read', this._args()).then((b64) => { this.value = toDataView(b64); return this.value; });
    }
    _write(value, withResponse) {
      let b64;
      try { b64 = toBase64(value); } catch (e) { return Promise.reject(e); }
      return call('write', this._args({ value: b64, withResponse: withResponse })).then(function () {});
    }
    writeValue(value) { return this._write(value, null); }
    writeValueWithResponse(value) { return this._write(value, true); }
    writeValueWithoutResponse(value) { return this._write(value, false); }
    startNotifications() { return call('notify', this._args({ enable: true })).then(() => this); }
    stopNotifications() { return call('notify', this._args({ enable: false })).then(() => this); }
    getDescriptor() { return Promise.reject(new DOMException('Descriptors are not supported.', 'NotSupportedError')); }
    getDescriptors() { return this.getDescriptor(); }
  }

  class BluetoothRemoteGATTService extends EventTarget {
    constructor(device, s) {
      super();
      this.device = device;
      this.uuid = s.uuid;
      this.isPrimary = true;
      this._id = s.id;
    }
    getCharacteristic(uuid) { return this.getCharacteristics(uuid).then(function (list) { return list[0]; }); }
    getCharacteristics(uuid) {
      let args;
      try { args = { device: this.device.id, service: this._id }; if (uuid !== undefined) args.uuid = resolveUUID(uuid); }
      catch (e) { return Promise.reject(e); }
      return call('getCharacteristics', args).then((list) => list.map((c) => {
        const key = this.device.id + '|' + c.id;
        let ch = characteristics.get(key);
        if (!ch) { ch = new BluetoothRemoteGATTCharacteristic(this, c); characteristics.set(key, ch); }
        return ch;
      }));
    }
  }

  class BluetoothRemoteGATTServer {
    constructor(device) { this.device = device; this.connected = false; }
    connect() {
      return call('connect', { device: this.device.id }).then(() => { this.connected = true; return this; });
    }
    disconnect() {
      call('disconnect', { device: this.device.id }).catch(function () {});
      this._dropped();
    }
    // BLE-07: exactly one gattserverdisconnected per established link.
    _dropped() {
      if (!this.connected) return;
      this.connected = false;
      fire(this.device, 'gattserverdisconnected');
    }
    getPrimaryService(uuid) { return this.getPrimaryServices(uuid).then(function (list) { return list[0]; }); }
    getPrimaryServices(uuid) {
      if (!this.connected) return Promise.reject(new DOMException('GATT Server is disconnected. Cannot retrieve services. (Re)connect first with `device.gatt.connect`.', 'NetworkError'));
      let args;
      try { args = { device: this.device.id }; if (uuid !== undefined) args.uuid = resolveUUID(uuid); }
      catch (e) { return Promise.reject(e); }
      return call('getServices', args).then((list) => list.map((s) => {
        const key = this.device.id + '|' + s.id;
        let svc = services.get(key);
        if (!svc) { svc = new BluetoothRemoteGATTService(this.device, s); services.set(key, svc); }
        return svc;
      }));
    }
  }

  class BluetoothDevice extends EventTarget {
    constructor(id, name) {
      super();
      this.id = id;
      this.name = name || undefined;
      this.gatt = new BluetoothRemoteGATTServer(this);
      this.ongattserverdisconnected = null;
      this.onadvertisementreceived = null;
      this._watching = false;
    }
    get watchingAdvertisements() { return this._watching; }
    // BLE-16: advertisementreceived fires (at most once a second) while watching.
    watchAdvertisements(options) {
      const signal = options && options.signal;
      if (signal && signal.aborted) return Promise.reject(new DOMException('The operation was aborted.', 'AbortError'));
      return call('watchAdvertisements', { device: this.id }).then(() => {
        if (signal && signal.aborted) { this._unwatch(); throw new DOMException('The operation was aborted.', 'AbortError'); }
        this._watching = true;
        if (signal) signal.addEventListener('abort', () => this._unwatch(), { once: true });
      });
    }
    _unwatch() {
      if (!this._watching) return;
      this._watching = false;
      call('unwatchAdvertisements', { device: this.id }).catch(function () {});
    }
    // BLE-21: removes the permission; getDevices() stops returning it.
    forget() {
      this._unwatch();
      this.gatt.disconnect();
      devices.delete(this.id);
      return call('forget', { device: this.id }).then(function () {});
    }
  }

  function deviceFor(d) {
    let device = devices.get(d.id);
    if (!device) { device = new BluetoothDevice(d.id, d.name); devices.set(d.id, device); }
    return device;
  }

  class Bluetooth extends EventTarget {
    constructor() { super(); this.onavailabilitychanged = null; }
    getAvailability() { return call('availability').then(Boolean); }
    // BLE-06: devices this site picked before, same ids, no prompt.
    getDevices() { return call('getDevices').then(function (list) { return (list || []).map(deviceFor); }); }
    requestDevice(options) {
      options = options || {};
      let request;
      try {
        const filters = (options.filters || []).map(function (f) {
          const o = {};
          if (f.services) o.services = f.services.map(resolveUUID);
          if (f.name != null) o.name = String(f.name);
          if (f.namePrefix != null) o.namePrefix = String(f.namePrefix);
          return o;
        });
        if (!options.acceptAllDevices && !filters.length) {
          throw new TypeError("Either 'filters' should be present or 'acceptAllDevices' should be true.");
        }
        request = {
          acceptAllDevices: !!options.acceptAllDevices,
          filters: filters,
          optionalServices: (options.optionalServices || []).map(resolveUUID)
        };
      } catch (e) { return Promise.reject(e); }
      return call('requestDevice', { options: request }).then(deviceFor);
    }
  }

  // Debug builds only: mirror the page's console and uncaught errors to the app's log.
  if (window.__ezbleDebug) {
    ['log', 'info', 'warn', 'error', 'debug'].forEach(function (level) {
      const original = console[level];
      console[level] = function () {
        try {
          const text = Array.prototype.map.call(arguments, function (a) {
            if (a instanceof Error) return a.name + ': ' + a.message;
            if (typeof a === 'object') { try { return JSON.stringify(a); } catch (e) { return String(a); } }
            return String(a);
          }).join(' ');
          handler.postMessage({ cmd: 'log', level: level, text: text.slice(0, 2000) });
        } catch (e) {}
        return original.apply(console, arguments);
      };
    });
    window.addEventListener('error', function (e) {
      try { handler.postMessage({ cmd: 'log', level: 'uncaught', text: String(e.message) + ' @ ' + e.filename + ':' + e.lineno }); } catch (x) {}
    });
    window.addEventListener('unhandledrejection', function (e) {
      const r = e.reason;
      try { handler.postMessage({ cmd: 'log', level: 'unhandledrejection', text: r && r.name ? r.name + ': ' + r.message : String(r) }); } catch (x) {}
    });
  }

  // window.EZBLE: app detection, versions and the native Bluetooth log (PERF-04, APP-10).
  const logEntries = [];
  const logListeners = new Set();
  const info = { app: null, bridge: null };
  function pushLog(entry) {
    logEntries.push(entry);
    if (logEntries.length > 5000) logEntries.splice(0, logEntries.length - 5000);
    logListeners.forEach(function (fn) { try { fn(entry); } catch (e) {} });
  }
  const ready = call('hello').then(function (r) {
    if (r) {
      info.app = r.app || null;
      info.bridge = r.bridge || null;
      (r.logs || []).forEach(pushLog);
    }
    return { app: info.app, bridge: info.bridge };
  }, function () { return { app: null, bridge: null }; });
  Object.defineProperty(window, 'EZBLE', {
    value: Object.freeze({
      get app() { return info.app; },
      get bridge() { return info.bridge; },
      ready: ready,
      onLog: function (fn) {
        logEntries.forEach(function (entry) { try { fn(entry); } catch (e) {} });
        logListeners.add(fn);
        return function () { logListeners.delete(fn); };
      },
      logs: function () { return logEntries.slice(); },
      // FS-04: call with true once every screen pads with env(safe-area-inset-*); the app then draws edge to edge.
      setEdgeToEdge: function (on) { return call('appearance', { edgeToEdge: !!on }).then(function () {}); },
      // PP-08: opens EZ BLE's page in iOS Settings (to allow Bluetooth). Resolves true if it opened.
      // When the rider comes back, check navigator.bluetooth.getAvailability() again.
      openSettings: function () { return call('openSettings').then(Boolean); },
      // Dev mode: the fake adapter, for automated tests. Values are byte arrays, typed arrays,
      // ArrayBuffers, DataViews or hex strings.
      virtual: Object.freeze({
        enable: function (on) { return call('virtual', { op: 'enable', on: on !== false }).then(function () {}); },
        add: function (spec) { return call('virtual', { op: 'add', spec: JSON.stringify(spec) }); },
        remove: function (id) { return call('virtual', { op: 'remove', id: id }).then(function () {}); },
        list: function () { return call('virtual', { op: 'list' }); },
        setValue: function (id, service, characteristic, value) {
          return call('virtual', { op: 'setValue', id: id, service: resolveUUID(service),
                                   characteristic: resolveUUID(characteristic), value: hexOf(value) }).then(function () {});
        },
        fault: function (id, options) { return call('virtual', { op: 'fault', id: id, options: options || {} }).then(function () {}); }
      })
    })
  });

  // FS-05: Screen Wake Lock backed by the app (UIApplication.isIdleTimerDisabled), no user gesture
  // needed. Replaces WebKit's own, which a WKWebView doesn't honour reliably. While any sentinel is
  // held, EZ BLE also treats a workout as running (FS-03).
  const sentinels = new Set();
  class WakeLockSentinel extends EventTarget {
    constructor() { super(); this.type = 'screen'; this.released = false; this.onrelease = null; }
    release() {
      if (this.released) return Promise.resolve();
      this.released = true;
      sentinels.delete(this);
      const done = call('wakeLock', { held: sentinels.size }).then(function () {});
      dispatch(this, new Event('release'));
      return done;
    }
  }
  const wakeLock = Object.freeze({
    request: function (type) {
      if (type !== undefined && type !== 'screen') return Promise.reject(new TypeError("Only 'screen' wake locks are supported."));
      const sentinel = new WakeLockSentinel();
      sentinels.add(sentinel);
      return call('wakeLock', { held: sentinels.size }).then(function () { return sentinel; });
    }
  });
  Object.defineProperty(Navigator.prototype, 'wakeLock', { get: function () { return wakeLock; }, configurable: true, enumerable: true });
  window.WakeLockSentinel = WakeLockSentinel;
  // As in Chrome and the spec: a hidden page loses its wake locks (each fires 'release'); pages
  // re-request when visible again. Without this, re-requests would pile up and never reach zero.
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState !== 'hidden' || !sentinels.size) return;
    Array.from(sentinels).forEach(function (s) { s.release(); });
  });

  // WEB-08: Web Share with files through the iOS share sheet. canShare({files}) is true for any
  // file type (PNG, JSON, FIT, XML, NDJSON…), unlike WebKit's own list.
  function readFile(file) {
    return new Promise(function (resolve, reject) {
      const reader = new FileReader();
      reader.onload = function () { const s = String(reader.result); resolve(s.slice(s.indexOf(',') + 1)); };
      reader.onerror = function () { reject(reader.error); };
      reader.readAsDataURL(file);
    });
  }
  function canShare(data) {
    if (!data) return false;
    return (data.files && data.files.length > 0) || data.text != null || data.url != null || data.title != null;
  }
  function share(data) {
    if (!canShare(data)) return Promise.reject(new TypeError('Nothing to share.'));
    const files = Array.from(data.files || []);
    return Promise.all(files.map(function (f) {
      return readFile(f).then(function (b64) { return { name: f.name || 'file', type: f.type || '', data: b64 }; });
    })).then(function (list) {
      const message = { files: list };
      if (data.title != null) message.title = String(data.title);
      if (data.text != null) message.text = String(data.text);
      if (data.url != null) message.url = new URL(String(data.url), location.href).href;
      return call('share', message);
    }).then(function () {});
  }
  Object.defineProperty(Navigator.prototype, 'share', { value: share, configurable: true, writable: true });
  Object.defineProperty(Navigator.prototype, 'canShare', { value: canShare, configurable: true, writable: true });

  const bluetooth = new Bluetooth();
  Object.defineProperty(Navigator.prototype, 'bluetooth', { get: function () { return bluetooth; }, configurable: true, enumerable: true });
  window.BluetoothUUID = Object.freeze({
    getService: resolveUUID, getCharacteristic: resolveUUID, getDescriptor: resolveUUID, canonicalUUID: canonicalUUID
  });
  window.BluetoothDevice = BluetoothDevice;
  window.BluetoothRemoteGATTServer = BluetoothRemoteGATTServer;
  window.BluetoothRemoteGATTService = BluetoothRemoteGATTService;
  window.BluetoothRemoteGATTCharacteristic = BluetoothRemoteGATTCharacteristic;

  function handle(e) {
    if (e.type === 'value') {
      const ch = characteristics.get(e.device + '|' + e.characteristic);
      if (ch) { ch.value = toDataView(e.value); fire(ch, 'characteristicvaluechanged'); }
      // Debug builds: custom (128-bit) characteristics are low-rate controls, worth seeing in the log.
      if (window.__ezbleDebug && ch && ch.uuid.indexOf('-0000-1000-8000-00805f9b34fb') < 0) {
        try { handler.postMessage({ cmd: 'log', level: 'value', text: ch.uuid.slice(0, 8) + ' ' + Array.from(new Uint8Array(ch.value.buffer, ch.value.byteOffset, ch.value.byteLength)).map(function (b) { return ('0' + b.toString(16)).slice(-2); }).join(' ') }); } catch (x) {}
      }
    } else if (e.type === 'disconnected') {
      const device = devices.get(e.device);
      if (device) device.gatt._dropped();
    } else if (e.type === 'log') {
      pushLog(e.entry);
    } else if (e.type === 'advertisement') {
      const device = devices.get(e.device);
      if (!device || !device._watching) return;
      const manufacturerData = new Map();
      Object.keys(e.manufacturerData || {}).forEach(function (k) { manufacturerData.set(Number(k), toDataView(e.manufacturerData[k])); });
      const ev = new Event('advertisementreceived', { bubbles: true });
      Object.defineProperties(ev, {
        device: { value: device },
        name: { value: e.name || undefined },
        rssi: { value: e.rssi == null ? undefined : e.rssi },
        txPower: { value: e.txPower == null ? undefined : e.txPower },
        appearance: { value: undefined },
        uuids: { value: Object.freeze((e.uuids || []).slice()) },
        manufacturerData: { value: manufacturerData },
        serviceData: { value: new Map() }
      });
      dispatch(device, ev);
    } else if (e.type === 'availability') {
      // BLE-15
      const ev = new Event('availabilitychanged', { bubbles: true });
      Object.defineProperty(ev, 'value', { value: !!e.value });
      dispatch(bluetooth, ev);
    }
  }

  function dispatch(target, ev) {
    target.dispatchEvent(ev);
    const h = target['on' + ev.type];
    if (typeof h === 'function') {
      try { h.call(target, ev); } catch (err) { setTimeout(function () { throw err; }); }
    }
  }

  // Called by the app. Events arrive in batches (at most one call per ~16 ms);
  // each one is dispatched separately, in order (BLE-11, PERF-02).
  Object.defineProperty(window, '__ezble', {
    value: Object.freeze({
      events: function (list) { for (let i = 0; i < list.length; i++) handle(list[i]); },
      event: handle
    })
  });
})();
"""#
}
