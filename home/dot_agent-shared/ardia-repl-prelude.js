const { openTab, openTabs, withTab, withTabs, useTab, getTabByTargetId, listTabs, listBrowserTabs, attachTab, attachBrowserTab, attachActiveTab, attachActiveBrowserTab, annotatedScreenshot, snapshot, readUrls, read, readPages, browse, page } = (() => {
  const pid = "__PID__";
  const g = globalThis;
  const own = (g.__agentTabs ??= []);
  const fail = (msg) => { throw new Error(`kpp: ${msg}`); };
  const userTabs = (what) => () => fail(`${what} reaches the user's own tabs; open one in the agents' profile with openTab(url)`);
  const isPage = (p) => !!p && typeof p === "object" && typeof p.goto === "function";
  const needPage = (what, f) => (p, ...rest) => (isPage(p) ? f(p, ...rest) : fail(`${what} needs a tab from openTab(url) as its first argument`));
  const openTab = async (url = "about:blank", o = {}) => {
    const r = await g.browse("tab", "new", "--background", "--profile", pid, ...(o.label ? ["--label", String(o.label)] : []), o.lean || o.instantMotion ? "about:blank" : String(url));
    if (!r || !r.ok) fail(`openTab: ${r && r.text}`);
    own.push(r.data.targetId);
    const p = await g.getTabByTargetId(r.data.targetId);
    if (o.lean || o.instantMotion) await p.goto(String(url), { lean: o.lean, instantMotion: o.instantMotion });
    return p;
  };
  const openTabs = (urls, o) => Promise.all([].concat(urls).map((u) => openTab(u, o)));
  const withTab = async (url, fn, o) => {
    const p = await openTab(url, o);
    try { return await fn(p); } finally { await g.closeTab(p); }
  };
  const withTabs = async (urls, fn, o) => {
    const ps = await openTabs(urls, o);
    try { return await fn(ps); } finally { await g.closeTabs(ps); }
  };
  const readUrls = (urls, o) => Promise.all([].concat(urls).map((u) => withTab(u, (p) => p.read(o))));
  const readPages = async (urls, o, maxChars) => {
    const pages = [];
    let next = 0;
    const work = async () => {
      while (next < urls.length) {
        const i = next++;
        try {
          pages[i] = await withTab(urls[i], async (p) => {
            const text = String(await p.read(o));
            const cut = maxChars && text.length > maxChars ? `\n… cut at ${maxChars} of ${text.length} characters` : "";
            return { head: `${await p.title()}\n${p.url()}`, text: (cut ? text.slice(0, maxChars) : text) + cut };
          });
        } catch (e) { pages[i] = { head: `✗ ${urls[i]}`, text: e.message, failed: true }; }
      }
    };
    await Promise.all([1, 2, 3, 4].map(work));
    pages.forEach((page, i) => console.log(`=== [${i + 1}/${pages.length}] ${page.head}\n${page.text}\n`));
    const failed = pages.filter((page) => page.failed).length;
    if (failed) console.log(`✗ ${failed} of ${pages.length} pages failed; each one says why above`);
  };
  const listTabs = async () => (await g.listTabs()).filter((t) => own.includes(t.targetId));
  const OWN = new Set("text perf react flow links click dblclick type fill press key keydown keyup keyboard hover focus check uncheck select drag edit-cell upload download scroll scrollintoview wait screenshot shot pdf snapshot snap eval evaluate js reload refresh back forward pushstate get is form query find mouse set network storage cookies state frame dialog console errors issues styles logpoint highlight trace profiler record".split(" "));
  const browse = (...args) => {
    const words = args.map(String).filter((w) => !w.startsWith("-"));
    const verb = words[0];
    if (verb === "read" && !words.slice(1).some((w) => /:\/\/|^about:/.test(w))) return g.browse(...args);
    if (OWN.has(verb)) return g.browse(...args);
    return fail(`browse("${verb}") inside the repl reaches beyond the agents' profile; use openTab(url) and the Page API`);
  };
  const missingPage = new Proxy({}, { get: () => fail("page is the user's active tab; use const p = await openTab(url)") });
  return {
    openTab, openTabs, withTab, withTabs, readUrls, read: readUrls, readPages, listTabs, listBrowserTabs: listTabs, browse,
    useTab: needPage("useTab", (p) => g.useTab(p)),
    getTabByTargetId: async (id) => (own.includes(id) ? g.getTabByTargetId(id) : fail("getTabByTargetId takes only tabs openTab opened")),
    attachTab: userTabs("attachTab"),
    attachBrowserTab: userTabs("attachBrowserTab"),
    attachActiveTab: userTabs("attachActiveTab"),
    attachActiveBrowserTab: userTabs("attachActiveBrowserTab"),
    annotatedScreenshot: needPage("annotatedScreenshot", (p, ...r) => g.annotatedScreenshot(p, ...r)),
    snapshot: needPage("snapshot", (p, ...r) => g.snapshot(p, ...r)),
    page: missingPage,
  };
})();
