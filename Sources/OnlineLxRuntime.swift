import Foundation
import JavaScriptCore
import CryptoKit
import CommonCrypto
import Security
import Compression

/// LX Music 自定义音源脚本（.js）运行时（iOS）。
/// - 系统 JavaScriptCore + 注入 `lx` API / utils / timers / request。
/// - 源由用户在 设置 → 在线音乐源 自行添加（type='lx', baseUrl=脚本地址），默认不内置任何源。
/// - 只提供 LX 需要的宿主能力；脚本下载 / 初始化 / 搜索 / 取链都有超时；加载脚本并发 ≤ 3。
enum LxRuntimeError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}

struct LxPlatformInfo: Equatable {
    let name: String
    let actions: [String]
    let qualitys: [String]
    var canSearch: Bool { actions.contains("search") }
    var canResolve: Bool { actions.contains("musicUrl") }
}

func lxSafeError(_ error: Error) -> String {
    let m = error.localizedDescription
    return m.count > 180 ? String(m.prefix(180)) + "…" : m
}

func lxSafeErrorText(_ text: String) -> String {
    text.count > 180 ? String(text.prefix(180)) + "…" : text
}

func lxLog(_ message: String) {
    print("[LX] \(message)")
}

final class LxScriptInstance {
    let source: OnlineSource
    let rawScript: String
    let metaName: String
    let metaJSON: String
    let fetchedViaMirror: String?
    let queue: DispatchQueue
    private(set) var platforms: [String: LxPlatformInfo] = [:]
    private(set) var platformOrder: [String] = []

    /// JavaScriptCore 宿主 shim：LX API、utils（buffer / crypto / zlib）、timers、request 回调桥、Buffer / btoa / URL。
    /// 不内置任何 LX 脚本；只在运行时给用户脚本提供 LX Music 的宿主接口。
    static let shimJS = #"""
(function () {
  'use strict';
  var __state = { handlers: Object.create(null), requests: Object.create(null), timers: Object.create(null), requestSeq: 1, timerSeq: 1 };
  globalThis.__lxState = __state;

  function safeText(v) {
    if (typeof v === 'string') return v;
    try { return JSON.stringify(v); } catch (e) { return String(v); }
  }
  function logLine(level, args) {
    try {
      var parts = [];
      for (var i = 0; i < args.length; i++) parts.push(safeText(args[i]));
      __lxHostLog(level + ': ' + parts.join(' ').slice(0, 600));
    } catch (e) {}
  }
  globalThis.console = {
    log: function () { logLine('log', arguments); },
    info: function () { logLine('info', arguments); },
    warn: function () { logLine('warn', arguments); },
    error: function () { logLine('error', arguments); },
    debug: function () {},
    group: function () {}, groupEnd: function () {}, groupCollapsed: function () {},
    table: function () {}, time: function () {}, timeEnd: function () {},
    trace: function () {}, assert: function () {}, dir: function () {}, count: function () {}
  };

  var B64CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  function b64encode(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i += 3) {
      var a = bytes[i], b = i + 1 < bytes.length ? bytes[i + 1] : 0, c = i + 2 < bytes.length ? bytes[i + 2] : 0;
      out += B64CHARS.charAt(a >> 2) + B64CHARS.charAt(((a & 3) << 4) | (b >> 4));
      out += i + 1 < bytes.length ? B64CHARS.charAt(((b & 15) << 2) | (c >> 6)) : '=';
      out += i + 2 < bytes.length ? B64CHARS.charAt(c & 63) : '=';
    }
    return out;
  }
  function b64decode(str) {
    var clean = String(str == null ? '' : str).replace(/[^A-Za-z0-9+/=]/g, '');
    var out = [];
    for (var i = 0; i < clean.length; i += 4) {
      var e1 = B64CHARS.indexOf(clean.charAt(i)), e2 = B64CHARS.indexOf(clean.charAt(i + 1));
      var c3 = clean.charAt(i + 2), c4 = clean.charAt(i + 3);
      var e3 = c3 === '=' ? -1 : B64CHARS.indexOf(c3);
      var e4 = c4 === '=' ? -1 : B64CHARS.indexOf(c4);
      if (e1 < 0 || e2 < 0) continue;
      out.push((e1 << 2) | (e2 >> 4));
      if (e3 >= 0) out.push(((e2 & 15) << 4) | (e3 >> 2));
      if (e3 >= 0 && e4 >= 0) out.push(((e3 & 3) << 6) | e4);
    }
    return new Uint8Array(out);
  }
  function utf8Encode(input) {
    var str = String(input == null ? '' : input);
    var out = [];
    for (var i = 0; i < str.length; i++) {
      var c = str.charCodeAt(i);
      if (c >= 0xD800 && c <= 0xDBFF && i + 1 < str.length) {
        var d = str.charCodeAt(i + 1);
        if (d >= 0xDC00 && d <= 0xDFFF) { c = 0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00); i++; }
      }
      if (c < 0x80) out.push(c);
      else if (c < 0x800) out.push(0xC0 | (c >> 6), 0x80 | (c & 63));
      else if (c < 0x10000) out.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
      else out.push(0xF0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    }
    return new Uint8Array(out);
  }
  function utf8Decode(bytes) {
    var out = '';
    var i = 0;
    while (i < bytes.length) {
      var c = bytes[i++];
      if (c < 0x80) { out += String.fromCharCode(c); continue; }
      var n = 0;
      if ((c & 0xE0) === 0xC0) { c &= 0x1F; n = 1; }
      else if ((c & 0xF0) === 0xE0) { c &= 0x0F; n = 2; }
      else if ((c & 0xF8) === 0xF0) { c &= 0x07; n = 3; }
      else { out += '\uFFFD'; continue; }
      for (var j = 0; j < n && i < bytes.length; j++) c = (c << 6) | (bytes[i++] & 63);
      if (c > 0xFFFF) { c -= 0x10000; out += String.fromCharCode(0xD800 + (c >> 10), 0xDC00 + (c & 1023)); }
      else out += String.fromCharCode(c);
    }
    return out;
  }
  function hexEncode(bytes) {
    var out = '';
    for (var i = 0; i < bytes.length; i++) out += (bytes[i] < 16 ? '0' : '') + bytes[i].toString(16);
    return out;
  }
  function hexDecode(str) {
    var s = String(str == null ? '' : str).replace(/[^0-9a-fA-F]/g, '');
    if (s.length % 2 === 1) s += '0';
    var out = [];
    for (var i = 0; i < s.length; i += 2) out.push(parseInt(s.substr(i, 2), 16));
    return new Uint8Array(out);
  }
  function normEncoding(e) {
    var x = String(e || 'utf8').toLowerCase().replace(/_/g, '-');
    if (x === 'utf8' || x === 'utf-8') return 'utf8';
    if (x === 'base64') return 'base64';
    if (x === 'hex') return 'hex';
    if (x === 'latin1' || x === 'binary') return 'latin1';
    return x;
  }
  function bytesFrom(input, encoding) {
    if (input == null) input = '';
    if (input instanceof Uint8Array) return new Uint8Array(input.buffer, input.byteOffset, input.byteLength);
    if (input instanceof ArrayBuffer) return new Uint8Array(input);
    var enc = normEncoding(encoding);
    if (enc === 'base64') return b64decode(String(input));
    if (enc === 'hex') return hexDecode(String(input));
    if (enc === 'latin1') {
      var s = String(input), a = new Uint8Array(s.length);
      for (var i = 0; i < s.length; i++) a[i] = s.charCodeAt(i) & 255;
      return a;
    }
    return utf8Encode(String(input));
  }
  function bytesTo(input, encoding) {
    if (input == null) input = '';
    var bytes = (input instanceof Uint8Array) ? input : bytesFrom(input, 'utf8');
    var enc = normEncoding(encoding);
    if (enc === 'base64') return b64encode(bytes);
    if (enc === 'hex') return hexEncode(bytes);
    if (enc === 'latin1') {
      var s = '';
      for (var i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
      return s;
    }
    return utf8Decode(bytes);
  }
  function makeBuffer(bytes) {
    var b = new Uint8Array(bytes);
    b.toString = function (enc) { return bytesTo(b, enc || 'utf8'); };
    try { b.__lxBuffer = true; } catch (e) {}
    return b;
  }
  globalThis.Buffer = {
    from: function (input, encoding) { return makeBuffer(bytesFrom(input, encoding || 'utf8')); },
    isBuffer: function (o) { return !!(o && o.__lxBuffer === true); },
    alloc: function (n) { return makeBuffer(new Uint8Array(Math.max(0, Number(n) || 0))); },
    concat: function (list) {
      var total = 0, arrs = [];
      for (var i = 0; i < list.length; i++) { var a = bytesFrom(list[i], 'utf8'); arrs.push(a); total += a.length; }
      var out = new Uint8Array(total), off = 0;
      for (var j = 0; j < arrs.length; j++) { out.set(arrs[j], off); off += arrs[j].length; }
      return makeBuffer(out);
    }
  };
  globalThis.btoa = function (str) {
    var s = String(str), b = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) {
      var c = s.charCodeAt(i);
      if (c > 255) throw new Error('InvalidCharacterError');
      b[i] = c;
    }
    return b64encode(b);
  };
  globalThis.atob = function (str) {
    var b = b64decode(String(str)), s = '';
    for (var i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
    return s;
  };

  function URLSearchParamsImpl(search) {
    this._pairs = [];
    var s = String(search || '').replace(/^\?/, '');
    if (s) {
      var parts = s.split('&');
      for (var i = 0; i < parts.length; i++) {
        var kv = parts[i].split('=');
        try {
          this._pairs.push([decodeURIComponent((kv[0] || '').replace(/\+/g, ' ')), decodeURIComponent((kv[1] || '').replace(/\+/g, ' '))]);
        } catch (e) { this._pairs.push([kv[0] || '', kv[1] || '']); }
      }
    }
  }
  URLSearchParamsImpl.prototype.get = function (k) {
    for (var i = 0; i < this._pairs.length; i++) if (this._pairs[i][0] === k) return this._pairs[i][1];
    return null;
  };
  URLSearchParamsImpl.prototype.append = function (k, v) { this._pairs.push([String(k), String(v)]); };
  URLSearchParamsImpl.prototype.set = function (k, v) {
    var found = false;
    for (var i = 0; i < this._pairs.length; i++) if (this._pairs[i][0] === k) { this._pairs[i][1] = String(v); found = true; }
    if (!found) this._pairs.push([String(k), String(v)]);
  };
  URLSearchParamsImpl.prototype.toString = function () {
    return this._pairs.map(function (p) { return encodeURIComponent(p[0]) + '=' + encodeURIComponent(p[1]); }).join('&');
  };
  globalThis.URLSearchParams = URLSearchParamsImpl;

  function URLImpl(input, base) {
    var s = String(input == null ? '' : input);
    if (base && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(s)) {
      var b = String(base);
      if (s.indexOf('//') === 0) s = b.split(':')[0] + ':' + s;
      else if (s.charAt(0) === '/') { var m0 = b.match(/^([a-zA-Z]+:\/\/[^\/]+)/); s = (m0 ? m0[1] : b) + s; }
      else s = b.replace(/[?#].*$/, '').replace(/[^\/]*$/, '') + s;
    }
    var m = s.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:)\/\/([^\/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/);
    if (!m) throw new TypeError('Invalid URL: ' + s);
    this.protocol = m[1].toLowerCase();
    this.host = m[2];
    this.hostname = m[2].replace(/:\d+$/, '');
    this.pathname = m[3] || '/';
    this.search = m[4] || '';
    this.hash = m[5] || '';
    this.href = s;
    this.origin = this.protocol + '//' + this.host;
    this.searchParams = new URLSearchParamsImpl(this.search);
  }
  URLImpl.prototype.toString = function () { return this.href; };
  URLImpl.prototype.toJSON = function () { return this.href; };
  globalThis.URL = URLImpl;

  globalThis.queueMicrotask = function (fn) { Promise.resolve().then(fn); };
  globalThis.setTimeout = function (fn, ms) {
    var args = Array.prototype.slice.call(arguments, 2);
    var id = __state.timerSeq++;
    __state.timers[id] = { fn: fn, args: args, repeatFlag: false };
    __lxHostTimer(id, Math.max(0, Number(ms) || 0), false);
    return id;
  };
  globalThis.setInterval = function (fn, ms) {
    var args = Array.prototype.slice.call(arguments, 2);
    var id = __state.timerSeq++;
    __state.timers[id] = { fn: fn, args: args, repeatFlag: true };
    __lxHostTimer(id, Math.max(1, Number(ms) || 1), true);
    return id;
  };
  globalThis.clearTimeout = function (id) { delete __state.timers[id]; __lxHostClearTimer(id); };
  globalThis.clearInterval = globalThis.clearTimeout;
  globalThis.__lxTimerFire = function (id) {
    var t = __state.timers[id];
    if (!t) return;
    if (!t.repeatFlag) delete __state.timers[id];
    try {
      if (typeof t.fn === 'function') t.fn.apply(null, t.args || []);
      else (0, eval)(String(t.fn));
    } catch (e) { logLine('timer error', [e && (e.stack || e.message) || e]); }
  };

  function looksLikeJson(text) {
    var s = String(text == null ? '' : text).trim();
    if (!s) return false;
    var a = s.charAt(0), b = s.charAt(s.length - 1);
    return (a === '{' && b === '}') || (a === '[' && b === ']') || (a === '"' && b === '"' && s.length >= 2);
  }

  function lxRequest(url, options, callback) {
    if (typeof options === 'function') { callback = options; options = {}; }
    if (typeof callback !== 'function') callback = function () {};
    var id = __state.requestSeq++;
    __state.requests[id] = { callback: callback };
    var opts = options || {};
    var optsJSON = '{}';
    try { optsJSON = JSON.stringify(opts); } catch (e) { optsJSON = '{}'; }
    try {
      __lxHostRequest(id, String(url), optsJSON);
    } catch (e) {
      delete __state.requests[id];
      try { callback(e); } catch (e2) {}
    }
  }
  globalThis.__lxRequestDone = function (id, errText, statusCode, headersJSON, bodyText, finalURL) {
    var entry = __state.requests[id];
    if (!entry) return;
    delete __state.requests[id];
    if (errText) {
      try { entry.callback(new Error(String(errText))); } catch (e) { logLine('request error callback', [e]); }
      return;
    }
    var body = bodyText;
    if (looksLikeJson(body)) {
      try { body = JSON.parse(body); } catch (e) {}
    }
    var headers = {};
    try { headers = JSON.parse(headersJSON || '{}'); } catch (e) {}
    var resp = { statusCode: Number(statusCode) || 0, headers: headers, body: body, url: finalURL || '' };
    try { entry.callback(null, resp, body); } catch (e) { logLine('request callback error', [e]); }
  };
  globalThis.__lxCall = function (callId, action, source, infoJSON) {
    try {
      var h = __state.handlers.request;
      if (typeof h !== 'function') throw new Error('LX 脚本没有注册 request 处理函数');
      var info = JSON.parse(infoJSON || '{}');
      Promise.resolve(h({ action: action, source: source, info: info })).then(function (result) {
        var payload;
        try { payload = JSON.stringify(result === undefined ? null : result); }
        catch (e) { __lxHostCallDone(callId, false, '结果无法序列化：' + (e && e.message || e)); return; }
        if (payload === undefined) payload = 'null';
        __lxHostCallDone(callId, true, payload);
      }, function (err) {
        __lxHostCallDone(callId, false, String(err && (err.message || err.stack) || err || '未知错误'));
      });
    } catch (e) {
      __lxHostCallDone(callId, false, String(e && (e.message || e.stack) || e || '未知错误'));
    }
  };

  var lx = {
    version: '2.0.0',
    env: 'desktop',
    currentScriptInfo: {},
    EVENT_NAMES: {
      request: 'request',
      inited: 'inited',
      updateAlert: 'updateAlert',
      error: 'error',
      onlineChanged: 'onlineChanged',
      showConfigView: 'showConfigView',
      showUpdateAlert: 'showUpdateAlert',
      configView: 'configView'
    },
    on: function (event, handler) {
      if (typeof handler === 'function') __state.handlers[event] = handler;
    },
    send: function (event, data) {
      if (event === 'inited') {
        try { __lxHostSetInited(JSON.stringify(data)); }
        catch (e) { __lxHostSetError('inited 数据无法序列化：' + (e && e.message || e)); }
      } else if (event === 'error') {
        __lxHostSetError(String(data && (data.message || data) || 'LX 脚本错误'));
      }
    },
    request: lxRequest,
    utils: {
      buffer: {
        from: function (input, encoding) { return makeBuffer(bytesFrom(input, encoding || 'utf8')); },
        bufToString: function (buf, encoding) { return bytesTo(buf || '', encoding || 'utf8'); }
      },
      crypto: {
        md5: function (str) { return __lxHostMD5(String(str)); },
        randomBytes: function (size) {
          return makeBuffer(b64decode(__lxHostRandomBase64(Math.max(0, Number(size) || 0))));
        },
        aesEncrypt: function (data, mode, key, iv) {
          var dataB = bytesFrom(data == null ? '' : data, 'utf8');
          var keyB = bytesFrom(key == null ? '' : key, 'utf8');
          var ivB = (iv == null || iv === '') ? new Uint8Array(0) : bytesFrom(iv, 'utf8');
          var res = __lxHostAES(b64encode(dataB), String(mode || 'aes-128-cbc'), b64encode(keyB), b64encode(ivB));
          if (res.indexOf('ERR:') === 0) throw new Error(res.slice(4));
          return makeBuffer(b64decode(res));
        },
        rsaEncrypt: function (data, key, padding) {
          var dataB = bytesFrom(data == null ? '' : data, 'utf8');
          var keyText = (key instanceof Uint8Array) ? utf8Decode(key) : String(key == null ? '' : key);
          var res = __lxHostRSA(b64encode(dataB), keyText, String(padding || ''));
          if (res.indexOf('ERR:') === 0) throw new Error(res.slice(4));
          return makeBuffer(b64decode(res));
        }
      },
      zlib: {
        inflate: function (data) {
          return new Promise(function (resolve, reject) {
            var res = __lxHostZlib('inflate', b64encode(bytesFrom(data, 'utf8')));
            if (res.indexOf('ERR:') === 0) reject(new Error(res.slice(4)));
            else resolve(makeBuffer(b64decode(res)));
          });
        },
        deflate: function (data) {
          return new Promise(function (resolve, reject) {
            var res = __lxHostZlib('deflate', b64encode(bytesFrom(data, 'utf8')));
            if (res.indexOf('ERR:') === 0) reject(new Error(res.slice(4)));
            else resolve(makeBuffer(b64decode(res)));
          });
        }
      },
      request: lxRequest
    }
  };
  globalThis.lx = lx;
})();
"""#

    private var context: JSContext?
    private var initCont: CheckedContinuation<Void, Error>?
    private var initSettled = false
    private var initedPayload: String?
    private var pendingCalls: [Int: CheckedContinuation<Any, Error>] = [:]
    private var pendingLabels: [Int: String] = [:]
    private var callSeq = 0
    private var timers: [Int: DispatchSourceTimer] = [:]
    private var session: URLSession
    private var disposed = false

    init(source: OnlineSource, script: String, metaJSON: String, metaName: String, viaMirror: String?, session: URLSession) {
        self.source = source
        self.rawScript = script
        self.metaJSON = metaJSON
        self.metaName = metaName
        self.fetchedViaMirror = viaMirror
        self.session = session
        self.queue = DispatchQueue(label: "cloudmusic.lx.\(source.id)", qos: .userInitiated)
    }

    deinit {
        timers.values.forEach { $0.cancel() }
    }

    var displayName: String { source.name.isEmpty ? metaName : source.name }

    func boot(timeout: TimeInterval = 25) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async {
                self.bootOnQueue(cont, timeout: timeout)
            }
        }
    }

    private func bootOnQueue(_ cont: CheckedContinuation<Void, Error>, timeout: TimeInterval) {
        initCont = cont
        lxLog("boot step ctx \(displayName)")
        let ctx = JSContext()!
        context = ctx
        ctx.exceptionHandler = { [weak self] _, exc in
            let m = exc?.toString() ?? "未知 JS 异常"
            lxLog("js exception source=\(self?.displayName ?? ""): \(m)")
        }
        lxLog("boot step blocks \(displayName)")
        installHostBlocks()

        lxLog("boot step shim \(displayName)")
        ctx.evaluateScript(Self.shimJS, withSourceURL: URL(string: "lx-shim.js"))
        if let exc = ctx.exception {
            failInit("LX 脚本环境初始化出错：\(exc.toString() ?? "JS 异常")")
            return
        }
        lxLog("boot step meta \(displayName)")
        ctx.evaluateScript("globalThis.lx.currentScriptInfo = \(metaJSON);", withSourceURL: URL(string: "lx-meta.js"))
        if let exc = ctx.exception {
            failInit("LX 脚本环境初始化出错：\(exc.toString() ?? "JS 异常")")
            return
        }

        lxLog("boot step script \(displayName) chars=\(rawScript.count)")
        ctx.evaluateScript(rawScript, withSourceURL: URL(string: "lx-source.js"))
        lxLog("boot step script returned \(displayName) settled=\(initSettled)")
        if let exc = ctx.exception {
            if initSettled {
                lxLog("js exception after inited source=\(displayName): \(exc.toString() ?? "")")
            } else {
                failInit("LX 脚本初始化出错：\(lxSafeErrorText(exc.toString() ?? "JS 异常"))")
                return
            }
        }
        if !initSettled {
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self, !self.initSettled else { return }
                self.failInit("LX 脚本初始化超时")
            }
        }
    }

    private func failInit(_ message: String) {
        guard !initSettled else { return }
        initSettled = true
        let c = initCont
        initCont = nil
        c?.resume(throwing: LxRuntimeError.message(message))
    }

    private func finishInit(_ payload: String) {
        guard !initSettled else { return }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sources = obj["sources"] as? [String: Any] else {
            failInit("LX 脚本初始化失败：没有返回 sources")
            return
        }
        let hasHandler = (context?.evaluateScript("typeof globalThis.__lxState.handlers.request === 'function'")?.toBool()) ?? false
        guard hasHandler else {
            failInit("LX 脚本初始化失败：没有注册 request 处理函数")
            return
        }
        var infos: [String: LxPlatformInfo] = [:]
        for (platform, raw) in sources {
            guard let d = raw as? [String: Any] else { continue }
            let actions = (d["actions"] as? [Any])?.compactMap { $0 as? String } ?? []
            let qualitys = (d["qualitys"] as? [Any])?.compactMap { $0 as? String } ?? []
            let name = (d["name"] as? String) ?? OnlineLxSupport.platformName(platform)
            infos[platform] = LxPlatformInfo(name: name, actions: actions, qualitys: qualitys)
        }
        guard !infos.isEmpty else {
            failInit("LX 脚本初始化失败：没有声明任何平台")
            return
        }
        platforms = infos
        let preferred = ["wy", "kw", "mg", "qs", "tx", "kg"]
        platformOrder = infos.keys.sorted { a, b in
            let ia = preferred.firstIndex(of: a) ?? 999
            let ib = preferred.firstIndex(of: b) ?? 999
            if ia != ib { return ia < ib }
            return a < b
        }
        initedPayload = payload
        initSettled = true
        let c = initCont
        initCont = nil
        c?.resume()
    }

    // MARK: - Host blocks

    // 必须是泛型 T：如果参数写成 Any，unsafeBitCast(Any -> AnyObject) 会重解释 existential
    // 容器而不是 block 对象，JSC 收到非法对象会在 setObject 时 SIGTRAP。
    private func expose<T>(_ name: String, _ block: T) {
        context?.setObject(unsafeBitCast(block, to: AnyObject.self), forKeyedSubscript: name as NSString)
    }

    private func installHostBlocks() {
        let setInited: @convention(block) (String) -> Void = { [weak self] payload in
            self?.queue.async { self?.handleSetInited(payload) }
        }
        let setError: @convention(block) (String) -> Void = { [weak self] message in
            self?.queue.async { self?.handleSetError(message) }
        }
        let logBlock: @convention(block) (String) -> Void = { message in
            if message.count < 500 { lxLog(message) }
        }
        let requestBlock: @convention(block) (Int, String, String) -> Void = { [weak self] id, url, optsJSON in
            self?.queue.async { self?.handleHostRequest(id: id, urlString: url, optionsJSON: optsJSON) }
        }
        let callDone: @convention(block) (Int, Bool, String) -> Void = { [weak self] id, ok, payload in
            self?.queue.async { self?.finishCall(id, ok: ok, payload: payload) }
        }
        let md5Block: @convention(block) (String) -> String = { text in
            let digest = Insecure.MD5.hash(data: Data(text.utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        let randomBlock: @convention(block) (Int) -> String = { size in
            let n = max(0, min(size, 4096))
            var bytes = [UInt8](repeating: 0, count: n)
            if n > 0 {
                bytes.withUnsafeMutableBytes { ptr in
                    _ = SecRandomCopyBytes(kSecRandomDefault, n, ptr.baseAddress!)
                }
            }
            return Data(bytes).base64EncodedString()
        }
        let aesBlock: @convention(block) (String, String, String, String) -> String = { data64, mode, key64, iv64 in
            guard let data = Data(base64Encoded: data64),
                  let key = Data(base64Encoded: key64) else { return "ERR:无效的 AES 输入" }
            let iv = Data(base64Encoded: iv64) ?? Data()
            do {
                let out = try Self.aesEncrypt(data: data, mode: mode, key: key, iv: iv)
                return out.base64EncodedString()
            } catch {
                return "ERR:" + lxSafeError(error)
            }
        }
        let rsaBlock: @convention(block) (String, String, String) -> String = { data64, keyText, padding in
            guard let data = Data(base64Encoded: data64) else { return "ERR:无效的 RSA 输入" }
            do {
                return try Self.rsaEncrypt(data: data, keyText: keyText, padding: padding).base64EncodedString()
            } catch {
                return "ERR:" + lxSafeError(error)
            }
        }
        let zlibBlock: @convention(block) (String, String) -> String = { op, data64 in
            guard let data = Data(base64Encoded: data64) else { return "ERR:无效的 zlib 输入" }
            guard let out = Self.zlib(op: op, data: data) else { return "ERR:zlib \(op) 失败" }
            return out.base64EncodedString()
        }
        let timerBlock: @convention(block) (Int, Double, Bool) -> Void = { [weak self] id, ms, repeatFlag in
            self?.queue.async { self?.scheduleTimer(id: id, ms: ms, repeatFlag: repeatFlag) }
        }
        let clearTimerBlock: @convention(block) (Int) -> Void = { [weak self] id in
            self?.queue.async { self?.clearTimer(id: id) }
        }
        expose("__lxHostSetInited", setInited)
        expose("__lxHostSetError", setError)
        expose("__lxHostLog", logBlock)
        expose("__lxHostRequest", requestBlock)
        expose("__lxHostCallDone", callDone)
        expose("__lxHostMD5", md5Block)
        expose("__lxHostRandomBase64", randomBlock)
        expose("__lxHostAES", aesBlock)
        expose("__lxHostRSA", rsaBlock)
        expose("__lxHostZlib", zlibBlock)
        expose("__lxHostTimer", timerBlock)
        expose("__lxHostClearTimer", clearTimerBlock)
    }

    private func handleSetInited(_ payload: String) {
        lxLog("host setInited \(displayName) bytes=\(payload.utf8.count) settled=\(initSettled)")
        if !initSettled {
            finishInit(payload)
        } else {
            initedPayload = payload
        }
    }

    private func handleSetError(_ message: String) {
        lxLog("host setError \(displayName): \(message)")
        if !initSettled {
            failInit("LX 脚本初始化失败：\(lxSafeErrorText(message))")
        } else {
            lxLog("script error source=\(displayName): \(message)")
        }
    }

    // MARK: - Calls

    func call(action: String, source platform: String, infoJSON: String, timeout: TimeInterval, label: String) async throws -> Any {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Any, Error>) in
            queue.async {
                guard !self.disposed, let ctx = self.context else {
                    cont.resume(throwing: LxRuntimeError.message("LX 脚本已释放"))
                    return
                }
                self.callSeq += 1
                let id = self.callSeq
                self.pendingCalls[id] = cont
                self.pendingLabels[id] = label
                let code = "globalThis.__lxCall(\(id), \(OnlineLxSupport.jsString(action)), \(OnlineLxSupport.jsString(platform)), \(OnlineLxSupport.jsString(infoJSON)));"
                ctx.evaluateScript(code, withSourceURL: URL(string: "lx-call.js"))
                if let exc = ctx.exception, self.pendingCalls[id] != nil {
                    self.finishCall(id, ok: false, payload: "JS 调用异常：\(exc.toString() ?? "")")
                }
                self.queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                    self?.timeoutCall(id)
                }
            }
        }
    }

    private func finishCall(_ id: Int, ok: Bool, payload: String) {
        guard let cont = pendingCalls.removeValue(forKey: id) else { return }
        pendingLabels.removeValue(forKey: id)
        if ok {
            if payload.isEmpty || payload == "null" {
                cont.resume(returning: NSNull())
                return
            }
            if let data = payload.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                cont.resume(returning: obj)
            } else {
                cont.resume(returning: payload)
            }
        } else {
            cont.resume(throwing: LxRuntimeError.message(lxSafeErrorText(payload)))
        }
    }

    private func timeoutCall(_ id: Int) {
        guard let cont = pendingCalls.removeValue(forKey: id) else { return }
        let label = pendingLabels.removeValue(forKey: id) ?? "LX 请求"
        cont.resume(throwing: LxRuntimeError.message("\(label)超时"))
    }

    // MARK: - lx.request

    private func handleHostRequest(id: Int, urlString: String, optionsJSON: String) {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            deliverRequest(id: id, error: "无效的请求地址", status: 0, headers: [:], body: "", finalURL: urlString)
            return
        }
        let opts = (optionsJSON.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        var req = URLRequest(url: url)
        req.httpMethod = ((opts["method"] as? String) ?? "GET").uppercased()
        let timeoutMs = max(500.0, min((opts["timeout"] as? NSNumber)?.doubleValue ?? 15000.0, 25000.0))
        req.timeoutInterval = timeoutMs / 1000.0

        var headers: [String: String] = [:]
        if let h = opts["headers"] as? [String: Any] {
            for (k, v) in h {
                if v is NSNull { continue }
                if let s = v as? String { headers[k] = s } else { headers[k] = String(describing: v) }
            }
        }
        if !headers.keys.contains(where: { $0.lowercased() == "user-agent" }) {
            headers["User-Agent"] = OnlineLxSupport.userAgent
        }
        var bodyData: Data?
        if let form = opts["form"], !(form is NSNull) {
            var pairs: [String] = []
            if let s = form as? String {
                bodyData = s.data(using: .utf8)
            } else if let d = form as? [String: Any] {
                for (k, v) in d {
                    if let arr = v as? [Any] {
                        for item in arr { pairs.append("\(Self.formEncode(k))=\(Self.formEncode(String(describing: item)))") }
                    } else if !(v is NSNull) {
                        pairs.append("\(Self.formEncode(k))=\(Self.formEncode(String(describing: v)))")
                    }
                }
                bodyData = pairs.joined(separator: "&").data(using: .utf8)
            }
            if !headers.keys.contains(where: { $0.lowercased() == "content-type" }) {
                headers["Content-Type"] = "application/x-www-form-urlencoded"
            }
        } else if let body = opts["body"], !(body is NSNull) {
            if let s = body as? String {
                bodyData = s.data(using: .utf8)
            } else if let n = body as? NSNumber {
                bodyData = n.stringValue.data(using: .utf8)
            } else if JSONSerialization.isValidJSONObject(body),
                      let d = try? JSONSerialization.data(withJSONObject: body) {
                bodyData = d
                if !headers.keys.contains(where: { $0.lowercased() == "content-type" }) {
                    headers["Content-Type"] = "application/json"
                }
            }
        }
        req.httpBody = bodyData
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        let task = session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self else { return }
            var headersOut: [String: String] = [:]
            var status = 0
            if let http = resp as? HTTPURLResponse {
                status = http.statusCode
                for (k, v) in http.allHeaderFields {
                    headersOut[String(describing: k).lowercased()] = String(describing: v)
                }
            }
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let finalURL = resp?.url?.absoluteString ?? urlString
            let errorText = err.map { $0.localizedDescription }
            self.queue.async {
                self.deliverRequest(id: id, error: errorText, status: status, headers: headersOut, body: body, finalURL: finalURL)
            }
        }
        task.resume()
    }

    private func deliverRequest(id: Int, error: String?, status: Int, headers: [String: String], body: String, finalURL: String) {
        guard let ctx = context, let fn = ctx.objectForKeyedSubscript("__lxRequestDone") else { return }
        let headersJSON: String = {
            if let d = try? JSONSerialization.data(withJSONObject: headers), let s = String(data: d, encoding: .utf8) { return s }
            return "{}"
        }()
        fn.call(withArguments: [id, error ?? NSNull(), status, headersJSON, body, finalURL])
        if let exc = ctx.exception {
            lxLog("__lxRequestDone threw: \(exc.toString() ?? "")")
        }
    }

    // MARK: - Timers

    private func scheduleTimer(id: Int, ms: Double, repeatFlag: Bool) {
        timers[id]?.cancel()
        let interval = max(0.001, ms / 1000.0)
        let t = DispatchSource.makeTimerSource(queue: queue)
        if repeatFlag {
            t.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(5))
        } else {
            t.schedule(deadline: .now() + interval)
        }
        t.setEventHandler { [weak self] in
            guard let self else { return }
            if !repeatFlag { self.timers.removeValue(forKey: id)?.cancel() }
            self.context?.evaluateScript("globalThis.__lxTimerFire(\(id));", withSourceURL: URL(string: "lx-timer.js"))
            if let exc = self.context?.exception {
                lxLog("timer threw: \(exc.toString() ?? "")")
            }
        }
        timers[id] = t
        t.resume()
    }

    private func clearTimer(id: Int) {
        timers.removeValue(forKey: id)?.cancel()
    }

    // MARK: - Crypto (CommonCrypto / CryptoKit / Security)

    static func aesEncrypt(data: Data, mode: String, key: Data, iv: Data) throws -> Data {
        let m = mode.lowercased()
        var options: CCOptions = CCOptions(kCCOptionPKCS7Padding)
        if m.contains("ecb") {
            options |= CCOptions(kCCOptionECBMode)
        } else if m.contains("cbc") {
            // CBC; iv 不足 16 字节按 0 补齐（与 Node / PC 空 IV 的行为对齐）
        } else {
            throw LxRuntimeError.message("不支持的 AES 模式：\(mode)")
        }
        guard key.count == kCCKeySizeAES128 || key.count == kCCKeySizeAES192 || key.count == kCCKeySizeAES256 else {
            throw LxRuntimeError.message("AES 密钥长度不支持：\(key.count)")
        }
        var ivBytes = [UInt8](repeating: 0, count: kCCBlockSizeAES128)
        if !m.contains("ecb") {
            let n = min(iv.count, kCCBlockSizeAES128)
            for i in 0..<n { ivBytes[i] = iv[iv.startIndex + i] }
        }
        var out = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var moved = 0
        let status: CCCryptorStatus = key.withUnsafeBytes { keyPtr in
            data.withUnsafeBytes { dataPtr in
                ivBytes.withUnsafeBytes { ivPtr in
                    CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), options,
                            keyPtr.baseAddress, key.count,
                            m.contains("ecb") ? nil : ivPtr.baseAddress,
                            dataPtr.baseAddress, data.count,
                            &out, out.count, &moved)
                }
            }
        }
        guard status == kCCSuccess else {
            throw LxRuntimeError.message("AES 加密失败（CCCrypt \(status)）")
        }
        return Data(out.prefix(moved))
    }

    static func rsaEncrypt(data: Data, keyText: String, padding: String) throws -> Data {
        let pem = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPKCS1 = pem.contains("BEGIN RSA PUBLIC KEY")
        let b64 = pem.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == " " })
            .filter { !$0.hasPrefix("-----") }.joined()
        guard var der = Data(base64Encoded: b64) else { throw LxRuntimeError.message("RSA 公钥不是有效 PEM") }
        if !isPKCS1, let pkcs1 = Self.extractPKCS1PublicKey(fromSPKI: der) { der = pkcs1 }
        let attrs: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        var err: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &err) else {
            throw LxRuntimeError.message("RSA 公钥解析失败")
        }
        let p = padding.lowercased()
        let algo: SecKeyAlgorithm = (p.contains("pkcs1") || p.contains("pkcs#1"))
            ? .rsaEncryptionPKCS1 : .rsaEncryptionOAEPSHA1
        guard let out = SecKeyCreateEncryptedData(key, algo, data as CFData, &err) else {
            throw LxRuntimeError.message("RSA 加密失败")
        }
        return out as Data
    }

    /// 从 X.509 SubjectPublicKeyInfo 中取出 PKCS#1 RSAPublicKey (BIT STRING)。
    private static func extractPKCS1PublicKey(fromSPKI der: Data) -> Data? {
        func readTLV(_ data: Data, _ idx: inout Int) -> (tag: UInt8, value: Data)? {
            guard idx + 2 <= data.count else { return nil }
            let tag = data[idx]
            var len = Int(data[idx + 1])
            var p = idx + 2
            if len & 0x80 != 0 {
                let n = len & 0x7f
                guard n > 0, n <= 4, p + n <= data.count else { return nil }
                len = 0
                for _ in 0..<n { len = (len << 8) | Int(data[p]); p += 1 }
            }
            guard len >= 0, p + len <= data.count else { return nil }
            let v = data.subdata(in: p..<(p + len))
            idx = p + len
            return (tag, v)
        }
        var i = 0
        guard let seq = readTLV(der, &i), seq.tag == 0x30 else { return nil }
        var j = 0
        guard let alg = readTLV(seq.value, &j), alg.tag == 0x30 else { return nil }
        guard let bit = readTLV(seq.value, &j), bit.tag == 0x03, bit.value.count > 1 else { return nil }
        let key = bit.value.dropFirst()
        guard key.first == 0x30 else { return nil }
        return Data(key)
    }

    static func zlib(op: String, data: Data) -> Data? {
        let src = [UInt8](data)
        if op == "inflate" {
            var cap = max(256, data.count * 4)
            for _ in 0..<10 {
                var dst = [UInt8](repeating: 0, count: cap)
                let n = src.withUnsafeBufferPointer { sp in
                    dst.withUnsafeMutableBufferPointer { dp in
                        compression_decode_buffer(dp.baseAddress!, cap, sp.baseAddress!, src.count, nil, COMPRESSION_ZLIB)
                    }
                }
                if n > 0 { return Data(dst.prefix(n)) }
                cap *= 2
            }
            return nil
        } else if op == "deflate" {
            var cap = max(256, data.count + 512)
            for _ in 0..<10 {
                var dst = [UInt8](repeating: 0, count: cap)
                let n = src.withUnsafeBufferPointer { sp in
                    dst.withUnsafeMutableBufferPointer { dp in
                        compression_encode_buffer(dp.baseAddress!, cap, sp.baseAddress!, src.count, nil, COMPRESSION_ZLIB)
                    }
                }
                if n > 0 { return Data(dst.prefix(n)) }
                cap *= 2
            }
            return nil
        }
        return nil
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}

// MARK: - Runtime (script fetch + cache + search/resolve)

final class OnlineLxRuntime {
    static let shared = OnlineLxRuntime()

    private let lock = NSLock()
    private var cache: [String: LxScriptInstance] = [:]
    private var loading: [String: Task<LxScriptInstance, Error>] = [:]
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        // 2.3.10：脚本只有几十 KB；单次 30s 会让“raw 超时→镜像→再镜像”叠到 1 分钟。降为 6s/12s 并并行竞速。
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 12
        session = URLSession(configuration: cfg)
    }

    private func cacheKey(_ source: OnlineSource) -> String {
        "\(source.id)|\(source.trimmedURL)"
    }

    func clearCache() {
        lock.lock()
        let old = cache
        cache.removeAll()
        loading.removeAll()
        lock.unlock()
        for (_, inst) in old { inst.queue.async { inst.clearAllTimersPublic() } }
    }

    func loadSource(_ source: OnlineSource) async throws -> LxScriptInstance {
        let key = cacheKey(source)
        lxLog("load start \(source.name)")
        lock.lock()
        if let inst = cache[key] { lock.unlock(); return inst }
        if let task = loading[key] { lock.unlock(); return try await task.value }
        let task = Task<LxScriptInstance, Error> { [weak self] in
            guard let self else { throw LxRuntimeError.message("运行时已释放") }
            lxLog("fetch \(source.name) ...")
            let fetched = try await self.fetchScriptText(source)
            lxLog("fetched \(source.name) bytes=\(fetched.text.utf8.count) via=\(fetched.viaMirror ?? "raw")")
            let meta = OnlineLxRuntime.parseMeta(fetched.text, fallbackName: source.name)
            let metaName = (meta["name"] as? String) ?? source.name
            let metaJSON: String = {
                if let d = try? JSONSerialization.data(withJSONObject: meta), let s = String(data: d, encoding: .utf8) { return s }
                return "{}"
            }()
            let inst = LxScriptInstance(source: source, script: fetched.text, metaJSON: metaJSON,
                                        metaName: metaName, viaMirror: fetched.viaMirror, session: self.session)
            lxLog("boot \(source.name) ...")
            try await inst.boot(timeout: 10)
            lxLog("loaded \(source.name) platforms=\(inst.platformOrder.joined(separator: ","))\(fetched.viaMirror == nil ? "" : " via=\(fetched.viaMirror!)")")
            return inst
        }
        loading[key] = task
        lock.unlock()
        do {
            let inst = try await task.value
            lock.lock()
            cache[key] = inst
            loading[key] = nil
            lock.unlock()
            return inst
        } catch {
            lock.lock()
            loading[key] = nil
            lock.unlock()
            throw error
        }
    }

    func testSource(_ source: OnlineSource) async -> OnlineSourceTestResult {
        let start = Date()
        let name = source.name.isEmpty ? "LX 音源" : source.name
        do {
            let inst = try await loadSource(source)
            let parts = inst.platformOrder.map { p -> String in
                let info = inst.platforms[p]
                let actions = info?.actions ?? []
                let q = info?.qualitys ?? []
                let actionLabel = actions.contains("search") ? "搜索+取链" : "取链"
                return "\(p)(\(actionLabel)，\(q.isEmpty ? "无音质" : q.joined(separator: "/")))"
            }
            var msg = "LX 脚本可用：\(parts.joined(separator: "；"))"
            if let via = inst.fetchedViaMirror { msg += "（脚本经加速镜像 \(via)）" }
            return OnlineSourceTestResult(id: source.id, name: name, ok: true, message: msg, ms: Int(Date().timeIntervalSince(start) * 1000))
        } catch {
            return OnlineSourceTestResult(id: source.id, name: name, ok: false, message: lxSafeError(error), ms: Int(Date().timeIntervalSince(start) * 1000))
        }
    }

    /// 加载所有启用源（并发 ≤ 3，按配置顺序返回）。
    func loadEnabled(_ sources: [OnlineSource]) async -> (loaded: [(OnlineSource, LxScriptInstance)], errors: [String]) {
        let enabled = sources.filter { $0.enabled && $0.isLX && !$0.trimmedURL.isEmpty }
        guard !enabled.isEmpty else { return ([], []) }
        var results = [Result<LxScriptInstance, Error>?](repeating: nil, count: enabled.count)
        // 2.3.10：17 个源一次并行（以前每批 3 个串行 6 轮，任一批慢就整体拖长）；脚本下载再并行竞速 + 磁盘缓存。
        await withTaskGroup(of: (Int, Result<LxScriptInstance, Error>).self) { group in
            for (i, s) in enabled.enumerated() {
                group.addTask { [weak self] in
                    guard let self else { return (i, .failure(LxRuntimeError.message("运行时已释放"))) }
                    do { return (i, .success(try await self.loadSource(s))) }
                    catch { return (i, .failure(error)) }
                }
            }
            for await (i, r) in group { results[i] = r }
        }
        var loaded: [(OnlineSource, LxScriptInstance)] = []
        var errors: [String] = []
        for (i, s) in enabled.enumerated() {
            switch results[i] {
            case .success(let inst): loaded.append((s, inst))
            case .failure(let e): errors.append("\(s.name)：\(lxSafeError(e))")
            case .none: break
            }
        }
        return (loaded, errors)
    }

    // MARK: - Search

    /// 2.3.10：搜索改为增量回调 + 更短超时。
    /// - 每完成一个 provider 就合并并回调 onProgress（UI 先到先显示，不再等最慢的源/全部结果）；
    /// - providerTimeout 28→9s；17 个源一起加载（并行竞速 + 磁盘缓存）；重复查询 5 分钟内直接用缓存。
    func search(keyword: String, sources: [OnlineSource], quality: Int = 0,
                providerTimeout: TimeInterval = 9,
                onProgress: (@MainActor (OnlineSearchProgress) -> Void)? = nil) async -> OnlineSearchOutcome {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return OnlineSearchOutcome(tracks: [], errors: ["请输入歌名或歌手"]) }
        let enabled = sources.filter { $0.enabled && $0.isLX && !$0.trimmedURL.isEmpty }
        guard !enabled.isEmpty else {
            return OnlineSearchOutcome(tracks: [], errors: ["还没有启用的在线音乐源：到 设置 → 在线音乐源 添加或启用"])
        }
        let (loaded, loadErrors) = await loadEnabled(enabled)
        var providers: [(source: OnlineSource, inst: LxScriptInstance, platform: String)] = []
        for (s, inst) in loaded {
            for p in inst.platformOrder {
                if inst.platforms[p]?.canSearch == true { providers.append((s, inst, p)) }
            }
        }
        if providers.isEmpty {
            return OnlineSearchOutcome(tracks: [], errors: loadErrors + [
                "当前启用的 LX 音源都不支持搜索（多数 LX 脚本只提供取链 musicUrl）；请同时启用一个支持搜索的 LX 源（如飞长道）"
            ])
        }
        let infoJSON: String = {
            if let d = try? JSONSerialization.data(withJSONObject: ["keyword": kw, "page": 1, "limit": OnlineLxSupport.maxSearchResults]),
               let s = String(data: d, encoding: .utf8) { return s }
            return "{\"keyword\":\(OnlineLxSupport.jsString(kw)),\"page\":1,\"limit\":24}"
        }()

        // 2.3.1：所有搜索 provider 并行（原先逐个串行，7 个 provider 叠加要 ~10s+）。
        // 每项返回 (providerIndex, 本地已按 key 去重的结果, 错误文本)；最后按 provider 顺序合并 / 全局去重，
        // 这样既缩短首屏等待，又保持结果顺序与“单平台失败只部分源失败”的语义。
        struct ProviderChunk {
            let tracks: [OnlineSearchTrack]
            let error: String?
        }
        var chunks = [ProviderChunk?](repeating: nil, count: providers.count)
        // 按 provider 顺序合并/去重；单平台失败只在其没有任何成功结果时上报（保留旧语义）。
        func mergedOutcome() -> OnlineSearchOutcome {
            var tracks: [OnlineSearchTrack] = []
            var failedByPlatform: [String: [String]] = [:]
            var succeededPlatforms = Set<String>()
            for (idx, provider) in providers.enumerated() {
                guard let chunk = chunks[idx] else { continue }
                if let err = chunk.error {
                    failedByPlatform[provider.platform, default: []].append(err)
                    continue
                }
                var count = 0
                for track in chunk.tracks {
                    if tracks.contains(where: { $0.key == track.key }) { continue }
                    let sig = "\(track.platform)|\(track.name)|\(track.artist)|\(track.album)".lowercased()
                    if tracks.contains(where: { "\($0.platform)|\($0.name)|\($0.artist)|\($0.album)".lowercased() == sig }) { continue }
                    tracks.append(track)
                    count += 1
                }
                if count > 0 {
                    succeededPlatforms.insert(provider.platform)
                    lxLog("search \(provider.source.name) platform=\(provider.platform) tracks=\(count)")
                }
            }
            var failed: [String] = []
            for (platform, messages) in failedByPlatform where !succeededPlatforms.contains(platform) {
                failed.append(contentsOf: messages)
            }
            return OnlineSearchOutcome(tracks: Array(tracks.prefix(OnlineLxSupport.maxSearchTotal)),
                                       errors: loadErrors + failed)
        }
        await onProgress?(OnlineSearchProgress(tracks: [], errors: loadErrors, completed: 0, total: providers.count))
        var completed = 0
        await withTaskGroup(of: (Int, ProviderChunk).self) { group in
            for (idx, provider) in providers.enumerated() {
                let source = provider.source
                let inst = provider.inst
                let platform = provider.platform
                group.addTask {
                    do {
                        let raw = try await inst.call(action: "search", source: platform, infoJSON: infoJSON,
                                                       timeout: providerTimeout, label: "LX 搜索")
                        let list: [Any] = {
                            if let arr = raw as? [Any] { return arr }
                            if let d = raw as? [String: Any] {
                                if let arr = d["list"] as? [Any] { return arr }
                                if let arr = d["data"] as? [Any] { return arr }
                                if let arr = d["songs"] as? [Any] { return arr }
                                return [d]
                            }
                            return []
                        }()
                        var local: [OnlineSearchTrack] = []
                        var seenKeys = Set<String>()
                        var seenSigs = Set<String>()
                        for item in list {
                            guard local.count < OnlineLxSupport.maxSearchResults else { break }
                            guard let track = Self.normalizeSearchItem(item, platform: platform, source: source,
                                                                      inst: inst, quality: quality) else { continue }
                            let sig = "\(track.platform)|\(track.name)|\(track.artist)|\(track.album)".lowercased()
                            if seenKeys.contains(track.key) || seenSigs.contains(sig) { continue }
                            seenKeys.insert(track.key); seenSigs.insert(sig)
                            local.append(track)
                        }
                        return (idx, ProviderChunk(tracks: local, error: nil))
                    } catch {
                        let msg = "\(source.name) · \(OnlineLxSupport.platformName(platform))：\(lxSafeError(error))"
                        return (idx, ProviderChunk(tracks: [], error: msg))
                    }
                }
            }
            for await (idx, chunk) in group {
                chunks[idx] = chunk
                completed += 1
                let partial = mergedOutcome()
                lxLog("search progress \(completed)/\(providers.count) tracks=\(partial.tracks.count) errors=\(partial.errors.count)")
                await onProgress?(OnlineSearchProgress(tracks: partial.tracks, errors: partial.errors,
                                                       completed: completed, total: providers.count))
            }
        }
        return mergedOutcome()
    }

    /// 2.3.10：部分 LX 搜索项可能自带 size/fileSize（字节或 "12.3 MB"）；有就用真实值。
    private static func parseRawSizeBytes(_ raw: [String: Any]) -> Int64? {
        for key in ["size", "fileSize", "filesize", "file_size", "_size", "sizeBytes", "fileSizeBytes", "dataSize", "contentLength"] {
            guard let v = raw[key], !(v is NSNull) else { continue }
            if let n = v as? NSNumber {
                let b = n.int64Value
                if b >= 20_000 && b <= 8_000_000_000 { return b }
            } else if let s = v as? String {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().replacingOccurrences(of: ",", with: "")
                if let b = Double(t), b >= 20_000 && b <= 8_000_000_000 { return Int64(b) }
                if let unitIdx = t.firstIndex(where: { $0 == "M" || $0 == "K" || $0 == "G" }) {
                    let num = Double(t[..<unitIdx]) ?? 0
                    let tail = t[unitIdx...]
                    // 只认明确的 "MB/KB/GB"（避免把品质串 "320k" 误当 320KB）。
                    let mult: Double
                    if tail.hasPrefix("GB") { mult = 1_073_741_824 }
                    else if tail.hasPrefix("MB") { mult = 1_048_576 }
                    else if tail.hasPrefix("KB") { mult = 1024 }
                    else { continue }
                    let b = num * mult
                    if b >= 20_000 && b <= 8_000_000_000 { return Int64(b) }
                }
            }
        }
        return nil
    }

    /// 2.3.10：搜索项大多不带文件大小 → 用 时长 × 该平台最高音质码率 估算（界面显示“约 X MB”）。
    private static func estimatedSizeBytes(durationMs: Int, quality: String) -> Int64 {
        guard durationMs > 0 else { return 0 }
        let q = quality.lowercased()
        let kbps: Double
        if q.contains("24bit") || q.contains("hi-res") || q.contains("hires") || q.contains("master") {
            kbps = 1800
        } else if q.contains("flac") || q.contains("ape") || q.contains("wav") || q.contains("lossless") {
            kbps = 900
        } else if let n = Int(q.prefix(while: { $0.isNumber })), n > 0 {
            kbps = Double(n)
        } else {
            kbps = 320
        }
        return Int64((Double(durationMs) / 1000.0) * kbps * 1000.0 / 8.0)
    }

    private static func normalizeSearchItem(_ rawAny: Any, platform: String, source: OnlineSource,
                                            inst: LxScriptInstance, quality: Int) -> OnlineSearchTrack? {
        guard let raw = rawAny as? [String: Any] else { return nil }
        let name = ((raw["name"] as? String) ?? (raw["songname"] as? String) ?? (raw["title"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let rawId: Any? = raw["id"] ?? raw["songmid"] ?? raw["songId"] ?? raw["mid"] ?? raw["hash"]
        guard let rawId, !(rawId is NSNull) else { return nil }
        let idString = "\(rawId)"
        guard !idString.isEmpty else { return nil }
        let singerRaw = raw["singer"] ?? raw["artist"] ?? raw["artists"]
        let singer = OnlineLxSupport.artistText(singerRaw)
        var album = (raw["albumName"] as? String) ?? (raw["album"] as? String) ?? ""
        if album.isEmpty, let a = raw["album"] as? [String: Any] { album = (a["name"] as? String) ?? "" }
        let platformInfo = inst.platforms[platform]
        let qlist = platformInfo?.qualitys ?? []
        let maxQuality = OnlineLxSupport.normalizeQualityList(qlist, qualityMode: quality).first ?? "128k"
        let cover: String = {
            if let s = raw["img"] as? String, !s.isEmpty { return s }
            if let s = raw["pic"] as? String, !s.isEmpty { return s }
            if let s = raw["picture"] as? String, !s.isEmpty { return s }
            if let s = raw["cover"] as? String, !s.isEmpty { return s }
            if let m = raw["meta"] as? [String: Any] {
                if let s = m["picture"] as? String { return s }
                if let s = m["pic"] as? String { return s }
                if let s = m["cover"] as? String { return s }
            }
            return ""
        }()
        let duration = OnlineLxSupport.parseIntervalMs(raw["interval"] ?? raw["duration"])
        let rawSizeBytes = Self.parseRawSizeBytes(raw)
        // 2.3.10：酷我等搜索项常缺 interval（duration=0）；仍要给用户一个 MB 参考值 → 按典型 4 分钟 × 最高音质估算。
        // 有 duration 的 qs 等结果按真实时长估；两者都标“约”。
        let effectiveDurationMs = duration > 0 ? duration : 240_000
        let sizeBytes: Int64 = rawSizeBytes ?? Self.estimatedSizeBytes(durationMs: effectiveDurationMs, quality: maxQuality)
        let sizeEstimated = rawSizeBytes == nil && sizeBytes > 0
        var musicInfo = raw
        musicInfo["name"] = name
        musicInfo["singer"] = singer
        musicInfo["albumName"] = album
        musicInfo["source"] = platform
        if musicInfo["id"] == nil { musicInfo["id"] = rawId }
        let musicInfoJSON: String = {
            if let d = try? JSONSerialization.data(withJSONObject: musicInfo), let s = String(data: d, encoding: .utf8) { return s }
            return "{}"
        }()
        let scriptName = source.name.isEmpty ? inst.metaName : source.name
        let pName = OnlineLxSupport.platformName(platform)
        return OnlineSearchTrack(
            key: "lx:\(source.id):\(platform):\(idString)",
            name: name,
            artist: singer,
            album: album,
            picUrl: cover,
            durationMs: duration,
            platform: platform,
            platformName: pName,
            sourceId: source.id,
            sourceLabel: scriptName,
            sourceDetail: "LX 脚本 · \(pName) · \(inst.metaName)",
            qualitySummary: "\(pName) · 最高 \(maxQuality)",
            sizeBytes: sizeBytes,
            sizeEstimated: sizeEstimated,
            musicInfoJSON: musicInfoJSON
        )
    }

    // MARK: - Resolve (musicUrl)

    func resolve(track: OnlineSearchTrack, sources: [OnlineSource], quality: Int = 0) async throws -> OnlineResolvedTrack {
        let enabled = sources.filter { $0.enabled && $0.isLX && !$0.trimmedURL.isEmpty }
        let ordered = enabled.filter { $0.id == track.sourceId } + enabled.filter { $0.id != track.sourceId }
        var failures: [String] = []
        var tried = 0
        // iOS 试听总预算 20s：410 死链 / 上游慢时按顺序回退但不要拖 40–80s。
        let started = Date()
        let deadline: TimeInterval = 20
        searchLoop: for source in ordered {
            if tried >= OnlineLxSupport.maxResolveScripts { break }
            if Date().timeIntervalSince(started) > deadline { break }
            let inst: LxScriptInstance
            do { inst = try await loadSource(source) }
            catch { failures.append("\(source.name)：\(lxSafeError(error))"); continue }
            guard let info = inst.platforms[track.platform], info.canResolve else { continue }
            tried += 1
            let qlist = OnlineLxSupport.normalizeQualityList(info.qualitys, qualityMode: quality)
            for q in qlist.prefix(3) {
                let elapsed = Date().timeIntervalSince(started)
                if elapsed > deadline { break searchLoop }
                do {
                    var musicInfoObj: Any = [String: Any]()
                    if let d = track.musicInfoJSON.data(using: .utf8),
                       let o = try? JSONSerialization.jsonObject(with: d) { musicInfoObj = o }
                    let infoDict: [String: Any] = ["type": q, "musicInfo": musicInfoObj]
                    let infoJSON: String = {
                        if let d = try? JSONSerialization.data(withJSONObject: infoDict), let s = String(data: d, encoding: .utf8) { return s }
                        return "{}"
                    }()
                    let raw = try await inst.call(action: "musicUrl", source: track.platform, infoJSON: infoJSON,
                                                   timeout: max(3, min(10, deadline - elapsed)), label: "LX 取链")
                    let urlStr = OnlineLxSupport.extractURL(raw)
                    guard let url = URL(string: urlStr), let scheme = url.scheme?.lowercased(),
                          scheme == "http" || scheme == "https" else {
                        throw LxRuntimeError.message("返回的不是 http(s) 播放地址")
                    }
                    var referer = ""
                    if let d = raw as? [String: Any], let r = d["referer"] as? String { referer = r }
                    let probe = try await Self.probePlayable(url: url, referer: referer)
                    guard probe.status == 200 || probe.status == 206 else {
                        throw LxRuntimeError.message("试听地址返回不可用状态 HTTP \(probe.status)")
                    }
                    let fallbackFormat = OnlineLxSupport.formatOfQuality(q)
                    let format = OnlineLxSupport.formatFromContentType(probe.contentType, url: url, fallback: fallbackFormat)
                    guard ["mp3", "m4a", "aac", "flac", "wav"].contains(format) else {
                        throw LxRuntimeError.message("iOS AVPlayer 不支持 \(format) 格式（HTTP \(probe.status)，\(probe.contentType)）")
                    }
                    return OnlineResolvedTrack(
                        url: url,
                        format: format,
                        bitrate: OnlineLxSupport.bitrateOfQuality(q),
                        qualityLabel: "\(q) · \(source.name)",
                        referer: referer
                    )
                } catch {
                    failures.append("\(source.name)(\(q))：\(lxSafeError(error))")
                }
            }
        }
        if failures.isEmpty {
            throw LxRuntimeError.message("没有已启用的 LX 音源支持 \(OnlineLxSupport.platformName(track.platform)) 取链")
        }
        throw LxRuntimeError.message("所有 LX 音源取链失败：\(failures.suffix(3).joined(separator: "；"))")
    }

    struct ProbeResult {
        let status: Int
        let contentType: String
    }

    /// Range: bytes=0-1023；只接受 200 / 206；用 content-type 定格式（audio/mp4 → m4a）。
    /// 用 URLSessionDataDelegate 在收到响应头后立刻 cancel 读取（不等 body；旧 bytes(for:) 在模拟器上可能挂住）。
    static func probePlayable(url: URL, referer: String = "") async throws -> ProbeResult {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 12
        req.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        req.setValue(OnlineLxSupport.userAgent, forHTTPHeaderField: "User-Agent")
        if !referer.isEmpty { req.setValue(referer, forHTTPHeaderField: "Referer") }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<ProbeResult, Error>) in
            let delegate = LxRangeProbeDelegate { result in
                switch result {
                case .success(let r):
                    lxLog("probe \(url.host ?? "") status=\(r.status) type=\(r.contentType)")
                    cont.resume(returning: ProbeResult(status: r.status, contentType: r.contentType))
                case .failure(let e): cont.resume(throwing: e)
                }
            }
            let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
            delegate.session = session
            let task = session.dataTask(with: req)
            task.resume()
        }
    }

    // MARK: - Script fetch

    struct FetchedScript {
        let text: String
        let viaMirror: String?
    }

    private static func stableHash(_ s: String) -> String {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h ^= UInt64(b); h = h &* 1099511628211 }
        return String(h, radix: 16)
    }

    private func scriptCacheURL(_ source: OnlineSource) -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("lx-script-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeID = source.id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }
        return dir.appendingPathComponent("\(String(safeID))-\(Self.stableHash(source.trimmedURL)).js")
    }

    /// 2.3.10：脚本磁盘缓存（3 天）。17 个源每次启动都去 raw.github / 两个镜像重新下载，是首搜近 1 分钟的主因之一。
    private func loadCachedScript(_ source: OnlineSource) -> String? {
        let url = scriptCacheURL(source)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let m = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(m) < 3 * 24 * 3600,
              let text = try? String(contentsOf: url, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    private func saveCachedScript(_ text: String, for source: OnlineSource) {
        try? text.write(to: scriptCacheURL(source), atomically: true, encoding: .utf8)
    }

    private func fetchScriptText(_ source: OnlineSource) async throws -> FetchedScript {
        if let cached = loadCachedScript(source) {
            lxLog("script cache hit \(source.name) bytes=\(cached.utf8.count)")
            return FetchedScript(text: cached, viaMirror: "disk-cache")
        }
        let raw = source.trimmedURL
        var candidates: [(url: String, via: String?)] = [(raw, nil)]
        // 2.3.10：原始链接与加速镜像**同时竞速**（以前 raw 25s 超时 → 镜像 25s → 再镜像 25s，单个脚本可等 75s）。
        if raw.contains("raw.githubusercontent.com") {
            candidates.append(("https://gh-proxy.com/" + raw, "gh-proxy.com"))
            candidates.append(("https://ghfast.top/" + raw, "ghfast.top"))
        }
        let fetched: FetchedScript? = await withTaskGroup(of: (FetchedScript?, String?, Error?).self) { group in
            for c in candidates {
                group.addTask { [weak self] in
                    guard let self else { return (nil, c.url, LxRuntimeError.message("运行时已释放")) }
                    do {
                        let text = try await self.fetchOneScript(urlString: c.url)
                        return (FetchedScript(text: text, viaMirror: c.via), nil, nil)
                    } catch {
                        return (nil, c.url, error)
                    }
                }
            }
            var lastURL = ""
            var lastError: Error = LxRuntimeError.message("下载 LX 脚本失败")
            for await r in group {
                if let ok = r.0 {
                    group.cancelAll()
                    return ok
                }
                if let u = r.1 { lastURL = u }
                if let e = r.2 { lastError = e }
            }
            lxLog("script fetch failed \(source.name) all candidates last=\(lastURL): \(lxSafeError(lastError))")
            return nil
        }
        guard let fetched else { throw LxRuntimeError.message("下载 LX 脚本失败（原始地址与镜像均失败）") }
        saveCachedScript(fetched.text, for: source)
        return fetched
    }

    private func fetchOneScript(urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else { throw LxRuntimeError.message("脚本地址无效") }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 6
        req.setValue(OnlineLxSupport.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/javascript,text/javascript,*/*", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw LxRuntimeError.message("下载 LX 脚本 HTTP \(status)") }
        guard data.count <= OnlineLxSupport.maxScriptBytes else { throw LxRuntimeError.message("LX 脚本过大（上限 4MB）") }
        guard let text = String(data: data, encoding: .utf8), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LxRuntimeError.message("LX 脚本为空")
        }
        return text
    }

    // MARK: - Metadata

    static func parseMeta(_ scriptText: String, fallbackName: String) -> [String: Any] {
        let head = String(scriptText.prefix(2500))
        var info: [String: Any] = [
            "name": fallbackName.isEmpty ? "LX 音源" : fallbackName,
            "description": "", "version": "", "author": "", "homepage": ""
        ]
        let ns = head as NSString
        let range = NSRange(location: 0, length: ns.length)
        if let re = try? NSRegularExpression(pattern: "/\\*\\*?([\\s\\S]*?)\\*/", options: []),
           let m = re.firstMatch(in: head, options: [], range: range), m.numberOfRanges > 1 {
            let block = ns.substring(with: m.range(at: 1))
            for key in ["name", "description", "version", "author", "homepage"] {
                if let kre = try? NSRegularExpression(pattern: "@\(key)\\s+([^\\r\\n]+)", options: []),
                   let km = kre.firstMatch(in: block, options: [], range: NSRange(location: 0, length: (block as NSString).length)) {
                    info[key] = (block as NSString).substring(with: km.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        info["rawScript"] = scriptText
        return info
    }
}

/// Range 探测：收到响应头就 cancel body；不走 URLSession.bytes(for:)（模拟器上曾挂住不回调）。
final class LxRangeProbeDelegate: NSObject, URLSessionDataDelegate {
    var session: URLSession?
    private let lock = NSLock()
    private var finished = false
    private var status = 0
    private var contentType = ""
    private var timeoutWork: DispatchWorkItem?
    private let completion: (Result<(status: Int, contentType: String), Error>) -> Void

    init(completion: @escaping (Result<(status: Int, contentType: String), Error>) -> Void) {
        self.completion = completion
        super.init()
        let work = DispatchWorkItem { [weak self] in
            self?.finish(.failure(LxRuntimeError.message("Range 探测超时")))
        }
        timeoutWork = work
        DispatchQueue.global().asyncAfter(deadline: .now() + 14, execute: work)
    }

    deinit { timeoutWork?.cancel() }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse {
            status = http.statusCode
            contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        }
        // 必须先 finish（标记 finished）再 cancel：cancel 会触发 didCompleteWithError(cancelled)，
        // 若先 cancel，会把这次成功响应误当成网络错误。
        finish(.success((status, contentType)))
        completionHandler(.cancel)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
        } else {
            finish(.success((status, contentType)))
        }
    }

    private func finish(_ result: Result<(status: Int, contentType: String), Error>) {
        lock.lock()
        if finished { lock.unlock(); return }
        finished = true
        lock.unlock()
        timeoutWork?.cancel()
        let s = session
        session = nil
        s?.invalidateAndCancel()
        completion(result)
    }
}

private extension LxScriptInstance {
    func clearAllTimersPublic() {}
}
