sap.ui.define([
    "uim/asp/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Fragment",
    "sap/m/SuggestionItem",
    "sap/base/i18n/Localization",
    "sap/ui/core/Theming"
], function (BaseController, JSONModel, Fragment, SuggestionItem, Localization, Theming) {
    "use strict";

    // Notifications are refreshed in the background while signed in.
    const NOTIFICATION_POLL_MS = 60000;
    const SUGGESTIONS = 3;

    return BaseController.extend("uim.asp.controller.App", {
        onInit: function () {
            this.getView().addStyleClass(this.getOwnerComponent().getContentDensityClass());
            this.setModel(new JSONModel({ busy: true, showNav: false, language: this._language() }), "app");
            this.getOwnerComponent().whenReady().finally(() => this.getModel("app").setProperty("/busy", false));
            this.getRouter().attachRouteMatched((event) => {
                const name = event.getParameter("name");
                this.getModel("app").setProperty("/showNav", name !== "launchpad" && name !== "login");
                document.title = this.text("appTitle");
                if (name !== "login") {
                    this._loadNotifications();
                }
            });
            this.getModel("session").bindProperty("/authenticated").attachChange(() => this._schedulePolling());
            this._schedulePolling();
        },

        onExit: function () {
            clearInterval(this._poll);
        },

        _language: function () {
            return Localization.getLanguage().slice(0, 2) === "de" ? "de" : "en";
        },

        // --- Notifications (GET /api/v1/asset-strategy-performance/notifications) ----------------------------------------
        _schedulePolling: function () {
            clearInterval(this._poll);
            if (this.session.isAuthenticated()) {
                this._poll = setInterval(() => this._loadNotifications(), NOTIFICATION_POLL_MS);
            } else {
                this.getModel("notifications").setData({ unread: 0, total: 0, items: [], attention: [], attentionTotal: 0 });
            }
        },

        _loadNotifications: async function () {
            if (!this.session.isAuthenticated()) {
                return;
            }
            try {
                const data = await this.api.get("asset-strategy-performance/notifications");
                (data.items || []).forEach((n) => {
                    n.actorText = n.actor && n.actor !== "system" ? this.text("notifications.by", [n.actor]) : this.text("notifications.system");
                });
                this.getModel("notifications").setData(data);
            } catch (e) {
                // keep the last state; 401 is handled centrally
            }
        },

        onNotifications: async function (event) {
            const source = event.getParameter("button");
            if (!this._notifications) {
                this._notifications = await Fragment.load({ id: this.getView().getId(), name: "uim.asp.view.fragments.Notifications", controller: this });
                this.getView().addDependent(this._notifications);
            }
            this._loadNotifications();
            this._notifications.openBy(source);
        },

        formatAttention: function (key, count) {
            return key ? this.text("alerts." + key, [count]) : "";
        },

        onRefreshNotifications: function () {
            this._loadNotifications();
        },

        /** Opens the object of a notification and marks it as read. */
        onNotificationPress: async function (event) {
            const n = event.getSource().getBindingContext("notifications").getObject();
            if (!n.read) {
                await this.api.post("asset-strategy-performance/notifications/" + encodeURIComponent(n.id) + "/read").catch(() => null);
            }
            this._loadNotifications();
            if (n.entitySet && n.entityId && this.meta(n.entitySet)) {
                this._notifications.close();
                this.getRouter().navTo("detail", { set: n.entitySet, id: encodeURIComponent(n.entityId) });
            } else if (n.entitySet === "users" && this.session.can("admin")) {
                this._notifications.close();
                this.getRouter().navTo("users");
            }
        },

        onNotificationClose: async function (event) {
            const n = event.getSource().getBindingContext("notifications").getObject();
            try {
                await this.api.del("asset-strategy-performance/notifications/" + encodeURIComponent(n.id));
            } catch (e) {
                this.showError(e);
            }
            this._loadNotifications();
        },

        onReadAllNotifications: async function () {
            await this.api.post("asset-strategy-performance/notifications/read-all").catch((e) => this.showError(e));
            this._loadNotifications();
        },

        onDismissAllNotifications: async function () {
            if (!(await this.confirm("notifications.confirmDismissAll"))) {
                return;
            }
            await this.api.del("asset-strategy-performance/notifications").catch((e) => this.showError(e));
            this._loadNotifications();
        },

        /** "Needs attention" entry → filtered list report (status and field filter of the backend catalog). */
        onAttentionPress: function (event) {
            const a = event.getSource().getBindingContext("notifications").getObject();
            this._notifications.close();
            this.openFilteredList(a.entitySet, a.status, a.filter);
        },

        // --- Central search (GET /api/v1/asset-strategy-performance/search) ----------------------------------------------
        onSuggest: async function (event) {
            const manager = event.getSource();
            const query = (event.getParameter("suggestValue") || "").trim();
            manager.destroySuggestionItems();
            if (query.length < 2) {
                return;
            }
            this._suggestQuery = query;
            try {
                const result = await this.api.get("asset-strategy-performance/search", { q: query, top: SUGGESTIONS });
                if (this._suggestQuery !== query) {
                    return; // a newer request is under way
                }
                manager.destroySuggestionItems();
                (result.groups || []).forEach((g) => g.items.forEach((item) => manager.addSuggestionItem(new SuggestionItem({
                    key: g.entitySet + "/" + item.id,
                    text: item.title,
                    description: this.setTitle(g.entitySet, false),
                    icon: g.icon
                }))));
                manager.suggest(true);
            } catch (e) {
                console.warn("search suggestions", e); // eslint-disable-line no-console
            }
        },

        onSearch: function (event) {
            const item = event.getParameter("suggestionItem");
            if (item && item.getKey()) {
                const [set, id] = item.getKey().split("/");
                this.getRouter().navTo("detail", { set: set, id: encodeURIComponent(id) });
                return;
            }
            const query = (event.getParameter("query") || "").trim();
            if (query) {
                this.getRouter().navTo("search", { query: encodeURIComponent(query) });
            }
        },

        // --- User menu ---------------------------------------------------------------------------
        onAvatarPressed: async function (event) {
            const avatar = event.getParameter("avatar");
            if (!this._userMenu) {
                this._userMenu = await Fragment.load({ id: this.getView().getId(), name: "uim.asp.view.fragments.UserMenu", controller: this });
                this.getView().addDependent(this._userMenu);
            }
            this.getModel("app").setProperty("/language", this._language());
            this._userMenu.openBy(avatar);
        },

        /** "Reliability Engineer, Asset Manager" from role ids. */
        formatRoleNames: function (roles) {
            const bundle = this.getBundle();
            return (roles || []).map((r) => bundle.hasText("roleName." + r) ? bundle.getText("roleName." + r) : r).join(", ");
        },

        /** "Tenant: ACME Appliances (acme)". */
        formatTenant: function (label, name, id) {
            return (label || "") + ": " + (name && name !== id ? name + " (" + id + ")" : (id || ""));
        },

        _closeUserMenu: function () {
            if (this._userMenu) {
                this._userMenu.close();
            }
        },

        onOpenUsers: function () {
            this._closeUserMenu();
            this.getRouter().navTo("users");
        },

        onOpenRoles: function () {
            this._closeUserMenu();
            this.getRouter().navTo("users", { tab: "roles" });
        },

        onOpenTenants: function () {
            this._closeUserMenu();
            this.getRouter().navTo("tenants");
        },

        onHelpFromMenu: function () {
            this._closeUserMenu();
            this.getRouter().navTo("help", { topic: "profile" });
        },

        onLogout: async function () {
            this._closeUserMenu();
            clearInterval(this._poll);
            await this.session.logout();
            this.getRouter().navTo("login", {}, true);
        },

        // --- Language (EN / DE) ------------------------------------------------------------------
        onLanguageSelect: function (event) {
            this.switchLanguage(event.getParameter("item").getKey());
        },

        /** Stores the language in this browser and in the profile (local users), then reloads all texts. */
        switchLanguage: async function (language) {
            if (language === this._language()) {
                return;
            }
            localStorage.setItem("asp.language", language);
            if (this.session.model.getProperty("/localLogin")) {
                await this.api.patch("auth/profile", { language: language }).catch(() => null);
            }
            window.location.reload();
        },

        // --- Profile (GET / PUT /api/v1/auth/profile) --------------------------------------------
        onOpenProfile: async function () {
            this._closeUserMenu();
            if (!this._profile) {
                this._profile = await Fragment.load({ id: this.getView().getId(), name: "uim.asp.view.fragments.Profile", controller: this });
                this.getView().addDependent(this._profile);
            }
            let profile;
            try {
                profile = await this.api.get("auth/profile");
            } catch (e) {
                const user = this.getModel("session").getProperty("/user");
                profile = Object.assign({ editable: false }, user);
            }
            profile.language = profile.language || this._language();
            profile.error = "";
            profile.emailState = "None";
            this.setModel(new JSONModel(profile), "profile");
            this._profile.open();
        },

        onSaveProfile: async function () {
            const model = this.getModel("profile");
            const p = model.getData();
            const email = (p.email || "").trim();
            if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
                model.setProperty("/emailState", "Error");
                return;
            }
            model.setProperty("/emailState", "None");
            const languageChanged = p.language !== this._language();
            try {
                const saved = await this.api.put("auth/profile", { displayName: (p.displayName || "").trim(), email: email, language: p.language });
                this._profile.close();
                this.session.patchUser({ displayName: saved.displayName, email: saved.email, language: saved.language });
                await this.session.refresh().catch(() => null);
                this.toast("profile.saved");
                if (languageChanged) {
                    localStorage.setItem("asp.language", p.language);
                    window.location.reload();
                }
            } catch (e) {
                model.setProperty("/error", [e.message].concat((e.details || []).map((x) => x.message)).join(" "));
            }
        },

        onCloseProfile: function () {
            this._profile.close();
        },

        // --- Settings (language, theme) ----------------------------------------------------------
        onOpenSettings: async function () {
            this._closeUserMenu();
            if (!this._settings) {
                this._settings = await Fragment.load({ id: this.getView().getId(), name: "uim.asp.view.fragments.Settings", controller: this });
                this.getView().addDependent(this._settings);
            }
            this.setModel(new JSONModel({ language: this._language(), theme: Theming.getTheme() }), "settings");
            this._settings.open();
        },

        onSaveSettings: function () {
            const s = this.getModel("settings").getData();
            localStorage.setItem("asp.theme", s.theme);
            Theming.setTheme(s.theme);
            this._settings.close();
            // a language change reloads so that all texts, formats and server messages switch consistently
            this.switchLanguage(s.language);
        },

        onCloseSettings: function () {
            this._settings.close();
        },

        // --- Change password ---------------------------------------------------------------------
        onOpenChangePassword: async function () {
            this._closeUserMenu();
            if (!this._password) {
                this._password = await Fragment.load({ id: this.getView().getId(), name: "uim.asp.view.fragments.ChangePassword", controller: this });
                this.getView().addDependent(this._password);
            }
            this.setModel(new JSONModel({ current: "", next: "", repeat: "", error: "" }), "pw");
            this._password.open();
        },

        onSavePassword: async function () {
            const pw = this.getModel("pw");
            const d = pw.getData();
            if (d.next !== d.repeat) {
                pw.setProperty("/error", this.text("password.mismatch"));
                return;
            }
            try {
                await this.api.post("auth/password", { currentPassword: d.current, newPassword: d.next });
                this._password.close();
                this.toast("password.changed");
            } catch (e) {
                pw.setProperty("/error", [e.message].concat((e.details || []).map((x) => x.message)).join(" "));
            }
        },

        onClosePassword: function () {
            this._password.close();
        }
    });
});
