(() => {
const C = window.QUEUECUT_CONFIG || {};
const configured = C.supabaseUrl && C.supabaseAnonKey &&
  !C.supabaseUrl.includes("YOUR-PROJECT") && !C.supabaseAnonKey.includes("YOUR_");
const client = configured
  ? window.supabase.createClient(C.supabaseUrl, C.supabaseAnonKey, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
    })
  : null;

let lang = localStorage.getItem("qc_lang") || "ar";
let session = null, profile = null, currentShop = null, shops = [], myTickets = [];
let realtimeChannel = null;
let view = "home"; // home | queue | dashboard | settings | admin | legal

const $ = id => document.getElementById(id);
const root = $("app");

const words = {
  ar: {
    login: "تسجيل الدخول", signup: "إنشاء حساب", logout: "تسجيل الخروج",
    email: "البريد الإلكتروني", password: "كلمة المرور", name: "الاسم الكامل", phone: "رقم الهاتف",
    customer: "زبون", barber: "حلاق", home: "الرئيسية", myQueue: "طابوري",
    dashboard: "لوحة الحلاق", shops: "الصالونات", join: "انضم للطابور", service: "الخدمة",
    position: "ترتيبك", waiting: "في الانتظار", serving: "دورك الآن", done: "مكتمل",
    cancel: "إلغاء", next: "بدء التالي", finish: "إنهاء الخدمة", noShow: "لم يحضر",
    addWalkin: "إضافة زبون مباشر", shopName: "اسم الصالون", city: "المدينة", address: "العنوان",
    createShop: "إنشاء صالون", save: "حفظ", noShop: "لا يوجد صالون مسجل لحسابك بعد.",
    loading: "جاري التحميل...", config: "أكمل إعداد Supabase في ملف config.js ثم أعد تحميل الصفحة.",
    cloud: "متصل بالسحابة", error: "حدث خطأ", authRequired: "سجّل الدخول أولاً",
    noTickets: "لا توجد تذاكر حالياً", price: "السعر (دج)", duration: "المدة (دقيقة)",
    addService: "إضافة خدمة", serviceName: "اسم الخدمة", success: "تم بنجاح",
    reset: "نسيت كلمة المرور؟", roleInfo: "لتصبح حلاقاً: سجّل دخولك ثم أنشئ صالونك.",
    localOnly: "هذا التطبيق يحتاج مشروع Supabase خاصاً بك.",
    eta: "الانتظار التقريبي", minutes: "دقيقة", open: "مفتوح", closed: "مغلق",
    toggleOpen: "فتح / إغلاق الصالون", openingHours: "ساعات العمل", settings: "الإعدادات",
    todayStats: "إحصائيات اليوم", revenue: "الإيرادات", served: "تم خدمتهم",
    noShowCount: "لم يحضروا", cancelled: "ملغى", walkinName: "اسم الزبون",
    selectService: "اختر الخدمة", queueEmpty: "الطابور فارغ", yourTurn: "حان دورك!",
    peopleAhead: "شخص أمامك", shopClosed: "الصالون مغلق حالياً",
    terms: "شروط الاستخدام", privacy: "سياسة الخصوصية", legal: "قانوني",
    resetQueue: "إعادة ضبط الطابور", confirmReset: "هل تريد إلغاء كل التذاكر النشطة؟",
    services: "الخدمات", deactivate: "تعطيل", active: "نشط",
    day0: "الأحد", day1: "الإثنين", day2: "الثلاثاء", day3: "الأربعاء",
    day4: "الخميس", day5: "الجمعة", day6: "السبت", closedDay: "مغلق",
    plan: "الخطة", free: "مجاني", starter: "أساسي", pro: "احترافي",
    noShops: "لا توجد صالونات نشطة حالياً", searchCity: "ابحث بالمدينة...",
    back: "رجوع", phoneShop: "هاتف الصالون", admin: "إدارة المنصة", editShop: "بيانات الصالون", requestPlan: "طلب ترقية الخطة", notificationPermission: "تفعيل إشعارات الدور", deactivateShop: "تعطيل الصالون", pending: "قيد المراجعة", approve: "موافقة", reject: "رفض", note: "ملاحظة", monthlyPrice: "السعر الشهري", servicesLimit: "حد الخدمات", ticketLimit: "حد التذاكر الشهري"
  },
  fr: {
    login: "Connexion", signup: "Créer un compte", logout: "Déconnexion",
    email: "E-mail", password: "Mot de passe", name: "Nom complet", phone: "Téléphone",
    customer: "Client", barber: "Barbier", home: "Accueil", myQueue: "Ma file",
    dashboard: "Espace barbier", shops: "Salons", join: "Rejoindre la file", service: "Service",
    position: "Position", waiting: "En attente", serving: "À vous", done: "Terminé",
    cancel: "Annuler", next: "Démarrer suivant", finish: "Terminer", noShow: "Absent",
    addWalkin: "Client sur place", shopName: "Nom du salon", city: "Ville", address: "Adresse",
    createShop: "Créer mon salon", save: "Enregistrer", noShop: "Aucun salon associé.",
    loading: "Chargement...", config: "Configurez Supabase dans config.js puis rechargez.",
    cloud: "Connecté au cloud", error: "Une erreur est survenue", authRequired: "Connectez-vous d'abord",
    noTickets: "Aucun ticket", price: "Prix (DA)", duration: "Durée (min)",
    addService: "Ajouter un service", serviceName: "Nom du service", success: "Succès",
    reset: "Mot de passe oublié ?", roleInfo: "Pour devenir barbier : créez votre salon après connexion.",
    localOnly: "Ce démarrage nécessite votre propre projet Supabase.",
    eta: "Attente estimée", minutes: "min", open: "Ouvert", closed: "Fermé",
    toggleOpen: "Ouvrir / Fermer le salon", openingHours: "Horaires", settings: "Paramètres",
    todayStats: "Stats du jour", revenue: "Recettes", served: "Servis",
    noShowCount: "Absents", cancelled: "Annulés", walkinName: "Nom du client",
    selectService: "Choisir un service", queueEmpty: "File vide", yourTurn: "C'est votre tour !",
    peopleAhead: "personne(s) devant", shopClosed: "Salon actuellement fermé",
    terms: "Conditions d'utilisation", privacy: "Politique de confidentialité", legal: "Légal",
    resetQueue: "Réinitialiser la file", confirmReset: "Annuler tous les tickets actifs ?",
    services: "Services", deactivate: "Désactiver", active: "Actif",
    day0: "Dimanche", day1: "Lundi", day2: "Mardi", day3: "Mercredi",
    day4: "Jeudi", day5: "Vendredi", day6: "Samedi", closedDay: "Fermé",
    plan: "Offre", free: "Gratuit", starter: "Starter", pro: "Pro",
    noShops: "Aucun salon actif", searchCity: "Rechercher une ville...",
    back: "Retour", phoneShop: "Téléphone du salon", admin: "Administration", editShop: "Informations du salon", requestPlan: "Demander une offre", notificationPermission: "Activer les notifications", deactivateShop: "Désactiver le salon", pending: "En attente", approve: "Approuver", reject: "Refuser", note: "Note", monthlyPrice: "Prix mensuel", servicesLimit: "Limite de services", ticketLimit: "Limite mensuelle de tickets"
  }
};

const t = k => (words[lang] && words[lang][k]) || k;
const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]));
const msg = (text, ok = true) => {
  const el = document.createElement("div");
  el.className = "toast " + (ok ? "ok" : "err");
  el.textContent = text;
  document.body.appendChild(el);
  setTimeout(() => el.remove(), 3200);
};
const fail = e => { console.error(e); msg((e && e.message) || t("error"), false); };

function stopRealtime() {
  if (realtimeChannel && client) {
    client.removeChannel(realtimeChannel);
    realtimeChannel = null;
  }
}

function startRealtime(shopId) {
  stopRealtime();
  if (!client || !shopId) return;
  realtimeChannel = client
    .channel("queue-" + shopId)
    .on("postgres_changes", { event: "*", schema: "public", table: "tickets", filter: "shop_id=eq." + shopId }, payload => {
      const row = payload.new || {};
      if (session && row.customer_id === session.user.id && row.status === "serving") {
        const noticeText = lang === "ar" ? "حان دورك الآن في الصالون!" : "C'est votre tour au salon !";
        msg(noticeText);
        if ("Notification" in window && Notification.permission === "granted") {
          try { new Notification("QueueCut", { body: noticeText, tag: "queuecut-" + row.id }); } catch (_) {}
        }
      }
      render().catch(fail);
    })
    .subscribe();
}

async function loadProfile() {
  if (!session) { profile = null; return; }
  const { data, error } = await client.from("profiles").select("*").eq("id", session.user.id).maybeSingle();
  if (error) throw error;
  profile = data;
}

async function loadShops() {
  const { data, error } = await client.from("shops").select("id,name,city,address,is_open,is_active").eq("is_active", true).order("name");
  if (error) throw error;
  shops = data || [];
}

async function loadMyShop() {
  if (!session) { currentShop = null; return; }
  const { data, error } = await client.from("shops").select("*").eq("owner_id", session.user.id).maybeSingle();
  if (error) throw error;
  currentShop = data;
}

async function loadMyTickets() {
  if (!session) { myTickets = []; return; }
  const { data, error } = await client
    .from("tickets")
    .select("*, services(name_ar,name_fr,duration_minutes,price_dzd), shops(name,city)")
    .eq("customer_id", session.user.id)
    .in("status", ["waiting", "serving"])
    .order("created_at", { ascending: false });
  if (error) throw error;
  myTickets = data || [];
}

async function init() {
  if (!configured) {
    root.innerHTML = `<div class="hero"><small>QUEUECUT</small><h1>${lang === "ar" ? "وقتك ثمين." : "Votre temps compte."}</h1><p class="notice">${t("config")}</p></div>`;
    return;
  }
  client.auth.onAuthStateChange((_ev, s) => {
    session = s;
    Promise.resolve().then(async () => {
      await loadProfile();
      await loadMyShop();
      await render();
    }).catch(fail);
  });
  const { data: { session: s } } = await client.auth.getSession();
  session = s;
  if (session) {
    await loadProfile();
    await loadMyShop();
  }
  await render();
}

function authForm(mode) {
  root.innerHTML = `
    <div class="card auth-card">
      <h2>${mode === "login" ? t("login") : t("signup")}</h2>
      ${mode === "signup" ? `<label>${t("name")}</label><input id="fullName" autocomplete="name">` : ""}
      <label>${t("email")}</label><input id="email" type="email" autocomplete="email">
      <label>${t("password")}</label><input id="password" type="password" autocomplete="${mode === "login" ? "current-password" : "new-password"}">
      ${mode === "signup" ? `<label>${t("phone")}</label><input id="phone" type="tel">` : ""}
      <button id="authSubmit" style="margin-top:14px;width:100%">${mode === "login" ? t("login") : t("signup")}</button>
      <p class="muted center" style="margin-top:12px">
        <a href="#" id="switchAuth">${mode === "login" ? t("signup") : t("login")}</a>
        ${mode === "login" ? ` · <a href="#" id="resetPw">${t("reset")}</a>` : ""}
      </p>
      <p class="muted center">${t("roleInfo")}</p>
    </div>`;
  $("switchAuth").onclick = e => { e.preventDefault(); authForm(mode === "login" ? "signup" : "login"); };
  if ($("resetPw")) $("resetPw").onclick = async e => {
    e.preventDefault();
    const email = $("email").value.trim();
    if (!email) return msg(t("email"), false);
    try {
      const { error } = await client.auth.resetPasswordForEmail(email);
      if (error) throw error;
      msg(t("success"));
    } catch (err) { fail(err); }
  };
  $("authSubmit").onclick = async () => {
    try {
      const email = $("email").value.trim();
      const password = $("password").value;
      if (mode === "login") {
        const { error } = await client.auth.signInWithPassword({ email, password });
        if (error) throw error;
      } else {
        const full_name = ($("fullName")?.value || "").trim();
        const phone = ($("phone")?.value || "").trim();
        const { error } = await client.auth.signUp({
          email, password,
          options: { data: { full_name, phone } }
        });
        if (error) throw error;
        msg(t("success"));
      }
    } catch (err) { fail(err); }
  };
}

async function renderHome() {
  await loadShops();
  const list = shops.map(s => `
    <div class="card shop" data-id="${s.id}">
      <div class="shop-icon">✂</div>
      <div class="shop-info">
        <strong>${esc(s.name)}</strong>
        <span class="muted">${esc(s.city)}${s.address ? " · " + esc(s.address) : ""}</span>
        <span class="pill ${s.is_open ? "pill-ok" : "pill-off"}">${s.is_open ? t("open") : t("closed")}</span>
      </div>
      <button class="sm" data-join="${s.id}">${t("join")}</button>
    </div>`).join("") || `<p class="muted center">${t("noShops")}</p>`;

  root.innerHTML = `
    <div class="hero">
      <small>QUEUECUT</small>
      <h1>${lang === "ar" ? "وقتك ثمين.<br>احجز دورك بذكاء." : "Votre temps compte.<br>Rejoignez la file intelligemment."}</h1>
      <p>${lang === "ar" ? "اكتشف الصالونات، انضم للطابور، وتابع دورك مباشرة." : "Trouvez un salon, rejoignez la file et suivez votre tour en direct."}</p>
    </div>
    <div class="row-between">
      <h2>${t("shops")}</h2>
      ${session ? `<button class="ghost" id="goQueue">${t("myQueue")}</button>` : ""}
    </div>
    <input id="cityFilter" placeholder="${t("searchCity")}" style="margin-bottom:10px">
    <div id="shopList">${list}</div>
    ${!session ? `<p class="notice">${t("authRequired")}</p>` : ""}
    <p class="legal-links"><a href="#" id="goTerms">${t("terms")}</a> · <a href="#" id="goPrivacy">${t("privacy")}</a></p>`;

  $("cityFilter").oninput = () => {
    const q = $("cityFilter").value.trim().toLowerCase();
    document.querySelectorAll("#shopList .shop").forEach(el => {
      const text = el.textContent.toLowerCase();
      el.style.display = !q || text.includes(q) ? "" : "none";
    });
  };
  document.querySelectorAll("[data-join]").forEach(btn => {
    btn.onclick = () => joinShop(btn.dataset.join);
  });
  if ($("goQueue")) $("goQueue").onclick = () => { view = "queue"; render(); };
  $("goTerms").onclick = e => { e.preventDefault(); view = "terms"; render(); };
  $("goPrivacy").onclick = e => { e.preventDefault(); view = "privacy"; render(); };
}

async function joinShop(shopId) {
  if (!session) return authForm("login");
  const shop = shops.find(s => s.id === shopId);
  if (!shop) return;
  if (!shop.is_open) return msg(t("shopClosed"), false);

  const { data: services, error } = await client
    .from("services").select("*").eq("shop_id", shopId).eq("is_active", true).order("sort_order");
  if (error) return fail(error);
  if (!services?.length) return msg(lang === "ar" ? "لا توجد خدمات" : "Aucun service", false);

  let eta = 0;
  try {
    const { data } = await client.rpc("estimate_wait_minutes", { p_shop_id: shopId });
    eta = data || 0;
  } catch (_) {}

  root.innerHTML = `
    <button class="ghost" id="backHome">← ${t("back")}</button>
    <div class="card">
      <h2>${esc(shop.name)}</h2>
      <p class="muted">${esc(shop.city)} · <span class="pill ${shop.is_open ? "pill-ok" : "pill-off"}">${shop.is_open ? t("open") : t("closed")}</span></p>
      <p><strong>${t("eta")}:</strong> ~${eta} ${t("minutes")}</p>
      <label>${t("selectService")}</label>
      <select id="svc">
        ${services.map(s => `<option value="${s.id}">${esc(lang === "ar" ? s.name_ar : s.name_fr)} — ${s.price_dzd} دج · ${s.duration_minutes} ${t("minutes")}</option>`).join("")}
      </select>
      <button id="doJoin" style="margin-top:14px;width:100%">${t("join")}</button>
    </div>`;
  $("backHome").onclick = () => { view = "home"; render(); };
  $("doJoin").onclick = async () => {
    try {
      const { error } = await client.rpc("join_queue", { p_shop_id: shopId, p_service_id: $("svc").value });
      if (error) throw error;
      msg(t("success"));
      view = "queue";
      render();
    } catch (e) { fail(e); }
  };
}

async function renderQueue() {
  if (!session) return authForm("login");
  await loadMyTickets();

  if (myTickets.length && myTickets[0].shop_id) {
    startRealtime(myTickets[0].shop_id);
  }

  const cards = await Promise.all(myTickets.map(async (q, i) => {
    let pos = 1;
    try {
      const { data: position, error: positionError } = await client.rpc("my_ticket_position", { p_ticket_id: q.id });
      if (positionError) throw positionError;
      pos = Number.isInteger(position) ? position : 1;
    } catch (_) {}

    const svcName = lang === "ar" ? q.services?.name_ar : q.services?.name_fr;
    const isServing = q.status === "serving";
    return `
      <div class="card ${isServing ? "card-hot" : ""}">
        <div class="row-between">
          <strong>${esc(q.shops?.name || "")}</strong>
          <span class="pill ${isServing ? "pill-hot" : ""}">${isServing ? t("serving") : t("waiting")}</span>
        </div>
        <p class="muted">${esc(svcName || "")} · ${esc(q.shops?.city || "")}</p>
        ${isServing
          ? `<p class="big-status">${t("yourTurn")}</p>`
          : `<p><strong>${t("position")}:</strong> ${pos} · ${pos - 1} ${t("peopleAhead")}</p>`}
        ${q.status === "waiting" ? `<button class="danger sm" data-cancel="${q.id}">${t("cancel")}</button>` : ""}
      </div>`;
  }));

  root.innerHTML = `
    <div class="row-between"><h2>${t("myQueue")}</h2><button class="ghost" id="backHome">← ${t("home")}</button></div>
    ${cards.length ? `<button class="ghost sm" id="enableNotices">${t("notificationPermission")}</button>` + cards.join("") : `<div class="card center muted">${t("noTickets")}</div>`}`;

  if ($("backHome")) $("backHome").onclick = () => { view = "home"; render(); };
  if ($("enableNotices")) $("enableNotices").onclick = async () => {
    if (!("Notification" in window)) return msg(lang === "ar" ? "المتصفح لا يدعم الإشعارات" : "Notifications non prises en charge", false);
    const permission = await Notification.requestPermission();
    msg(permission === "granted" ? t("success") : (lang === "ar" ? "لم يتم تفعيل الإشعارات" : "Notifications refusées"), permission === "granted");
  };
  document.querySelectorAll("[data-cancel]").forEach(btn => {
    btn.onclick = async () => {
      try {
        const { error } = await client.rpc("cancel_my_ticket", { p_ticket_id: btn.dataset.cancel });
        if (error) throw error;
        msg(t("success"));
        render();
      } catch (e) { fail(e); }
    };
  });
}

async function renderDashboard() {
  if (!session) return authForm("login");
  await loadMyShop();

  if (!currentShop) {
    root.innerHTML = `
      <div class="card">
        <h2>${t("createShop")}</h2>
        <label>${t("shopName")}</label><input id="sname">
        <label>${t("city")}</label><input id="scity">
        <label>${t("address")}</label><input id="saddr">
        <button id="createShopBtn" style="margin-top:14px;width:100%">${t("createShop")}</button>
      </div>`;
    $("createShopBtn").onclick = async () => {
      try {
        const { error } = await client.rpc("create_my_shop", {
          p_name: $("sname").value.trim(),
          p_city: $("scity").value.trim(),
          p_address: $("saddr").value.trim()
        });
        if (error) throw error;
        msg(t("success"));
        await loadProfile();
        await loadMyShop();
        render();
      } catch (e) { fail(e); }
    };
    return;
  }

  startRealtime(currentShop.id);

  const { data: tickets, error: te } = await client
    .from("tickets")
    .select("*, services(name_ar,name_fr,duration_minutes,price_dzd)")
    .eq("shop_id", currentShop.id)
    .in("status", ["waiting", "serving"])
    .order("created_at", { ascending: true });
  if (te) throw te;

  const { data: services } = await client
    .from("services").select("*").eq("shop_id", currentShop.id).order("sort_order");

  let stats = { waiting: 0, serving: 0, done_today: 0, cancelled_today: 0, no_show_today: 0, revenue_today: 0 };
  try {
    const { data } = await client.rpc("shop_today_stats", { p_shop_id: currentShop.id });
    if (data) stats = data;
  } catch (_) {}

  const queueHtml = (tickets || []).map((q, i) => `
    <div class="person">
      <span class="num">${i + 1}</span>
      <div>
        <b>${esc(q.customer_name)}${q.is_walkin ? " · walk-in" : ""}</b>
        <div class="muted">${esc(lang === "ar" ? q.services?.name_ar : q.services?.name_fr || "")}</div>
      </div>
      <span class="pill ${q.status === "serving" ? "pill-hot" : ""}">${q.status === "serving" ? t("serving") : t("waiting")}</span>
    </div>`).join("") || `<p class="muted">${t("queueEmpty")}</p>`;

  root.innerHTML = `
    <div class="hero barber-hero">
      <small>QUEUECUT BUSINESS · ${t("plan")}: ${t(currentShop.plan || "free")}</small>
      <h1>${esc(currentShop.name)}</h1>
      <p>${esc(currentShop.city)} · <span class="pill ${currentShop.is_open ? "pill-ok" : "pill-off"}">${currentShop.is_open ? t("open") : t("closed")}</span></p>
    </div>
    <div class="stats-grid">
      <div class="stat"><strong>${stats.waiting}</strong><span>${t("waiting")}</span></div>
      <div class="stat"><strong>${stats.serving}</strong><span>${t("serving")}</span></div>
      <div class="stat"><strong>${stats.done_today}</strong><span>${t("served")}</span></div>
      <div class="stat"><strong>${stats.revenue_today}</strong><span>${t("revenue")} دج</span></div>
    </div>
    <div class="actions">
      <button id="next">${t("next")}</button>
      <button class="dark" id="finish">${t("finish")}</button>
      <button class="ghost" id="noShow">${t("noShow")}</button>
    </div>
    <div class="card"><h3>${t("dashboard")}</h3>${queueHtml}</div>
    <div class="card">
      <h3>${t("addWalkin")}</h3>
      <label>${t("walkinName")}</label><input id="wname">
      <label>${t("selectService")}</label>
      <select id="wsvc">${(services || []).filter(s => s.is_active).map(s =>
        `<option value="${s.id}">${esc(lang === "ar" ? s.name_ar : s.name_fr)}</option>`).join("")}</select>
      <button id="addWalkin" style="margin-top:10px">${t("addWalkin")}</button>
    </div>
    <div class="card">
      <h3>${t("addService")}</h3>
      <label>${t("serviceName")} (AR)</label><input id="sar">
      <label>${t("serviceName")} (FR)</label><input id="sfr">
      <div class="grid">
        <div><label>${t("price")}</label><input id="price" type="number" min="0"></div>
        <div><label>${t("duration")}</label><input id="duration" type="number" min="5" max="240" value="25"></div>
      </div>
      <button id="addService" style="margin-top:12px">${t("addService")}</button>
      <div style="margin-top:14px">
        ${(services || []).map(s => `
          <div class="row-between svc-row">
            <span>${esc(lang === "ar" ? s.name_ar : s.name_fr)} · ${s.price_dzd} دج · ${s.is_active ? t("active") : t("deactivate")}</span>
            ${s.is_active ? `<button class="ghost sm" data-deact="${s.id}">${t("deactivate")}</button>` : ""}
          </div>`).join("")}
      </div>
    </div>
    <div class="actions">
      <button class="ghost" id="toggleOpen">${t("toggleOpen")}</button>
      <button class="ghost" id="goSettings">${t("settings")}</button>
      <button class="danger ghost" id="resetQ">${t("resetQueue")}</button>
    </div>`;

  $("next").onclick = async () => {
    try {
      const { error } = await client.rpc("start_next_ticket", { p_shop_id: currentShop.id });
      if (error) throw error;
      render();
    } catch (e) { fail(e); }
  };
  $("finish").onclick = async () => {
    try {
      const { error } = await client.rpc("finish_current_ticket", { p_shop_id: currentShop.id });
      if (error) throw error;
      render();
    } catch (e) { fail(e); }
  };
  $("noShow").onclick = async () => {
    try {
      const { error } = await client.rpc("mark_no_show", { p_shop_id: currentShop.id });
      if (error) throw error;
      msg(t("success"));
      render();
    } catch (e) { fail(e); }
  };
  $("addWalkin").onclick = async () => {
    try {
      const { error } = await client.rpc("add_walkin", {
        p_shop_id: currentShop.id,
        p_service_id: $("wsvc").value,
        p_customer_name: $("wname").value.trim()
      });
      if (error) throw error;
      msg(t("success"));
      render();
    } catch (e) { fail(e); }
  };
  $("addService").onclick = async () => {
    try {
      const { error } = await client.from("services").insert({
        shop_id: currentShop.id,
        name_ar: $("sar").value.trim(),
        name_fr: $("sfr").value.trim(),
        price_dzd: Number($("price").value) || 0,
        duration_minutes: Number($("duration").value) || 25
      });
      if (error) throw error;
      msg(t("success"));
      render();
    } catch (e) { fail(e); }
  };
  document.querySelectorAll("[data-deact]").forEach(btn => {
    btn.onclick = async () => {
      try {
        const { error } = await client.from("services").update({ is_active: false }).eq("id", btn.dataset.deact);
        if (error) throw error;
        msg(t("success"));
        render();
      } catch (e) { fail(e); }
    };
  });
  $("toggleOpen").onclick = async () => {
    try {
      const { error } = await client.rpc("set_shop_open", {
        p_shop_id: currentShop.id,
        p_is_open: !currentShop.is_open
      });
      if (error) throw error;
      msg(t("success"));
      render();
    } catch (e) { fail(e); }
  };
  $("resetQ").onclick = async () => {
    if (!confirm(t("confirmReset"))) return;
    try {
      const { error } = await client.rpc("reset_daily_queue", { p_shop_id: currentShop.id });
      if (error) throw error;
      msg(t("success"));
      render();
    } catch (e) { fail(e); }
  };
  $("goSettings").onclick = () => { view = "settings"; render(); };
}

async function renderAdmin() {
  if (!session || profile?.role !== "admin") { view = "home"; return render(); }
  const [{ data, error }, { data: shopData, error: shopError }] = await Promise.all([
    client.rpc("admin_list_subscription_requests"), client.rpc("admin_list_shops")
  ]);
  if (error) throw error;
  if (shopError) throw shopError;
  const rows = data || [], adminShops = shopData || [];
  root.innerHTML = `
    <div class="row-between"><h2>${t("admin")}</h2><button class="ghost" id="adminHome">← ${t("home")}</button></div>
    <div class="card"><h3>${t("requestPlan")}</h3>
      ${rows.map(r => `<div class="svc-row">
        <div class="row-between"><b>${esc(r.shop_name)}</b><span class="pill">${esc(r.status)}</span></div>
        <p class="muted">${esc(r.requested_plan)} · ${new Date(r.created_at).toLocaleString()}</p>
        <p>${esc(r.note || "")}</p>
        ${r.status === "pending" ? `<div class="actions"><button class="sm" data-approve="${r.id}">${t("approve")}</button><button class="danger sm" data-reject="${r.id}">${t("reject")}</button></div>` : ""}
      </div>`).join("") || `<p class="muted">${t("noTickets")}</p>`}
    </div>
    <div class="card"><h3>${t("shops")}</h3>
      ${adminShops.map(shop => `<div class="svc-row"><div class="row-between"><b>${esc(shop.name)}</b><span class="pill">${esc(shop.plan)}</span></div>
        <p class="muted">${esc(shop.city)} · ${shop.is_active ? t("active") : t("deactivate")}</p>
        <button class="${shop.is_active ? "danger" : "sm"}" data-shop-toggle="${shop.id}" data-active="${shop.is_active ? "1" : "0"}">${shop.is_active ? t("deactivateShop") : (lang === "ar" ? "إعادة التفعيل" : "Réactiver")}</button>
      </div>`).join("") || `<p class="muted">${t("noShops")}</p>`}
    </div>
    <p class="notice">Admin access must be assigned manually to a trusted account in Supabase. Never create a public admin signup.</p>`;
  $("adminHome").onclick = () => { view = "home"; render(); };
  document.querySelectorAll("[data-shop-toggle]").forEach(btn => btn.onclick = async () => {
    try {
      const { error: e } = await client.rpc("admin_set_shop_active", { p_shop_id: btn.dataset.shopToggle, p_active: btn.dataset.active !== "1" });
      if (e) throw e;
      msg(t("success")); render();
    } catch (e) { fail(e); }
  });
  document.querySelectorAll("[data-approve],[data-reject]").forEach(btn => btn.onclick = async () => {
    try {
      const id = btn.dataset.approve || btn.dataset.reject;
      const { error: e } = await client.rpc("admin_review_subscription", { p_request_id: id, p_approve: !!btn.dataset.approve });
      if (e) throw e;
      msg(t("success")); render();
    } catch (e) { fail(e); }
  });
}

async function renderSettings() {
  if (!currentShop) { view = "dashboard"; return render(); }
  const hours = currentShop.opening_hours || {};
  const days = [0, 1, 2, 3, 4, 5, 6];

  root.innerHTML = `
    <button class="ghost" id="backDash">← ${t("dashboard")}</button>
    <div class="card">
      <h2>${t("openingHours")}</h2>
      ${days.map(d => {
        const h = hours[String(d)];
        const closed = !h || h === null;
        return `
          <div class="hours-row">
            <label class="day-label">${t("day" + d)}</label>
            <label class="check"><input type="checkbox" data-day="${d}" class="day-open" ${closed ? "" : "checked"}> ${t("open")}</label>
            <input type="time" data-open="${d}" value="${h?.open || "09:00"}" ${closed ? "disabled" : ""}>
            <input type="time" data-close="${d}" value="${h?.close || "19:00"}" ${closed ? "disabled" : ""}>
          </div>`;
      }).join("")}
      <button id="saveHours" style="margin-top:14px;width:100%">${t("save")}</button>
    </div>
    <div class="card">
      <h3>${t("editShop")}</h3>
      <label>${t("shopName")}</label><input id="editShopName" maxlength="100" value="${esc(currentShop.name)}">
      <label>${t("city")}</label><input id="editShopCity" maxlength="80" value="${esc(currentShop.city)}">
      <label>${t("address")}</label><input id="editShopAddress" value="${esc(currentShop.address || "")}">
      <label>${t("phoneShop")}</label><input id="editShopPhone" type="tel" value="${esc(currentShop.phone || "")}">
      <button id="saveShop" style="margin-top:12px;width:100%">${t("save")}</button>
    </div>
    <div class="card">
      <h3>${t("plan")}: <strong>${t(currentShop.plan || "free")}</strong></h3>
      <p class="muted">${currentShop.plan_expires_at ? new Date(currentShop.plan_expires_at).toLocaleDateString() : (lang === "ar" ? "لا يوجد تاريخ انتهاء مسجل" : "Aucune date d'expiration")}</p>
      <label>${t("requestPlan")}</label>
      <select id="planRequest"><option value="starter">Starter</option><option value="pro">Pro</option></select>
      <label>${t("note")}</label><input id="planNote" maxlength="500" placeholder="CCP / Virement / ...">
      <button id="sendPlanRequest" style="margin-top:10px;width:100%">${t("requestPlan")}</button>
    </div>
    <div class="card"><h3>${t("deactivateShop")}</h3><p class="muted">${lang === "ar" ? "سيختفي الصالون من قائمة الزبائن، ويمكن إعادة تفعيله لاحقاً من الإدارة." : "Le salon sera masqué aux clients. Contactez l'administration pour le réactiver."}</p><button class="danger" id="deactivateMyShop">${t("deactivateShop")}</button></div>`;

  document.querySelectorAll(".day-open").forEach(cb => {
    cb.onchange = () => {
      const d = cb.dataset.day;
      document.querySelector(`[data-open="${d}"]`).disabled = !cb.checked;
      document.querySelector(`[data-close="${d}"]`).disabled = !cb.checked;
    };
  });

  $("backDash").onclick = () => { view = "dashboard"; render(); };
  $("saveHours").onclick = async () => {
    try {
      const newHours = {};
      days.forEach(d => {
        const open = document.querySelector(`.day-open[data-day="${d}"]`).checked;
        if (!open) {
          newHours[String(d)] = null;
        } else {
          newHours[String(d)] = {
            open: document.querySelector(`[data-open="${d}"]`).value,
            close: document.querySelector(`[data-close="${d}"]`).value
          };
        }
      });
      const { error } = await client.rpc("update_opening_hours", {
        p_shop_id: currentShop.id,
        p_hours: newHours
      });
      if (error) throw error;
      msg(t("success"));
      await loadMyShop();
    } catch (e) { fail(e); }
  };
  $("saveShop").onclick = async () => {
    try {
      const { error } = await client.rpc("update_my_shop", {
        p_shop_id: currentShop.id, p_name: $("editShopName").value.trim(),
        p_city: $("editShopCity").value.trim(), p_address: $("editShopAddress").value.trim(),
        p_phone: $("editShopPhone").value.trim()
      });
      if (error) throw error;
      await loadMyShop(); msg(t("success")); render();
    } catch (e) { fail(e); }
  };
  $("sendPlanRequest").onclick = async () => {
    try {
      const { error } = await client.rpc("request_plan_change", {
        p_shop_id: currentShop.id, p_plan: $("planRequest").value, p_note: $("planNote").value.trim()
      });
      if (error) throw error;
      msg(lang === "ar" ? "تم إرسال طلب الاشتراك للمراجعة" : "Demande envoyée pour examen");
    } catch (e) { fail(e); }
  };
  $("deactivateMyShop").onclick = async () => {
    if (!confirm(lang === "ar" ? "هل تريد تعطيل الصالون؟" : "Désactiver ce salon ?")) return;
    try {
      const { error } = await client.rpc("deactivate_my_shop", { p_shop_id: currentShop.id });
      if (error) throw error;
      await loadMyShop(); view = "home"; msg(t("success")); render();
    } catch (e) { fail(e); }
  };
}

function renderLegal(type) {
  const isTerms = type === "terms";
  const title = isTerms ? t("terms") : t("privacy");
  const bodyAr = isTerms
    ? `<p>باستخدامك لتطبيق QueueCut، فإنك توافق على استخدام الخدمة بشكل قانوني ومسؤول. الحلاقون مسؤولون عن دقة معلومات صالوناتهم وخدماتهم. QueueCut منصة وسيطة لإدارة الطوابير وليست طرفاً في العلاقة بين الزبون والحلاق.</p>
       <p>يُمنع إساءة استخدام النظام أو محاولة التلاعب بالطوابير. نحتفظ بالحق في تعليق الحسابات المخالفة. الخدمة تُقدَّم «كما هي» دون ضمانات مطلقة للتوفر.</p>`
    : `<p>نجمع الحد الأدنى من البيانات اللازمة لتشغيل الخدمة: الاسم، البريد الإلكتروني، رقم الهاتف الاختياري، وبيانات الطوابير. تُخزَّن البيانات لدى مزود الاستضافة (Supabase) وفق سياساته الأمنية.</p>
       <p>لا نبيع بياناتك الشخصية. يمكنك طلب حذف حسابك عبر التواصل معنا. باستخدام التطبيق فإنك توافق على هذه السياسة.</p>`;
  const bodyFr = isTerms
    ? `<p>En utilisant QueueCut, vous acceptez d'utiliser le service de manière légale et responsable. Les barbiers sont responsables de l'exactitude des informations de leur salon. QueueCut est une plateforme de gestion de files d'attente et n'est pas partie à la relation client-barbier.</p>
       <p>Tout abus ou manipulation des files est interdit. Nous pouvons suspendre les comptes non conformes. Le service est fourni « en l'état ».</p>`
    : `<p>Nous collectons le minimum de données nécessaires : nom, e-mail, téléphone optionnel et données de file. Les données sont hébergées chez Supabase selon ses politiques de sécurité.</p>
       <p>Nous ne vendons pas vos données personnelles. Vous pouvez demander la suppression de votre compte. L'utilisation de l'application vaut acceptation de cette politique.</p>`;

  root.innerHTML = `
    <button class="ghost" id="backHome">← ${t("back")}</button>
    <div class="card legal-card">
      <h2>${title}</h2>
      ${lang === "ar" ? bodyAr : bodyFr}
      <p class="muted">QueueCut · ${new Date().getFullYear()}</p>
    </div>`;
  $("backHome").onclick = () => { view = "home"; render(); };
}

async function render() {
  if (!configured) {
    root.innerHTML = `<div class="hero"><small>QUEUECUT</small><h1>QueueCut</h1><p class="notice">${t("config")}</p></div>`;
    return;
  }

  // Header buttons
  const langBtn = $("lang");
  const authBtn = $("authBtn");
  const navBarber = $("navBarber");
  if (langBtn) langBtn.textContent = lang === "ar" ? "FR" : "ع";
  if (authBtn) authBtn.textContent = session ? t("logout") : t("login");
  if (navBarber) {
    navBarber.style.display = session ? "" : "none";
    navBarber.textContent = profile?.role === "barber" || currentShop ? t("dashboard") : t("createShop");
  }
  const adminBtn = $("navAdmin");
  if (adminBtn) adminBtn.style.display = session && profile?.role === "admin" ? "" : "none";

  document.documentElement.lang = lang;
  document.documentElement.dir = lang === "ar" ? "rtl" : "ltr";

  if (view === "terms") return renderLegal("terms");
  if (view === "privacy") return renderLegal("privacy");
  if (view === "settings") return renderSettings();
  if (view === "admin") return renderAdmin();
  if (view === "queue") return renderQueue();
  if (view === "dashboard") return renderDashboard();
  return renderHome();
}

// Global header handlers
$("lang").onclick = () => {
  lang = lang === "ar" ? "fr" : "ar";
  localStorage.setItem("qc_lang", lang);
  render().catch(fail);
};
$("authBtn").onclick = async () => {
  if (session) {
    stopRealtime();
    await client.auth.signOut();
    session = null;
    profile = null;
    currentShop = null;
    view = "home";
    render();
  } else {
    authForm("login");
  }
};
$("navBarber").onclick = () => {
  if (!session) return authForm("login");
  view = "dashboard";
  render().catch(fail);
};
$("navHome").onclick = () => {
  view = "home";
  render().catch(fail);
};
if ($("navAdmin")) $("navAdmin").onclick = () => {
  if (profile?.role !== "admin") return msg("Admin only", false);
  view = "admin";
  render().catch(fail);
};

init().catch(fail);
})();
