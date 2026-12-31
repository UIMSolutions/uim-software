sap.ui.define([
    "uim/asp/controller/BaseController",
    "sap/ui/model/json/JSONModel"
], function (BaseController, JSONModel) {
    "use strict";

    const TOP = 10;

    /** Result page of the central search (GET /api/v1/asset-strategy-performance/search?q=&top=): one list per entity set. */
    return BaseController.extend("uim.asp.controller.Search", {
        helpTopic: "search",

        onInit: function () {
            this.setModel(new JSONModel({ query: "", summary: "", groups: [] }), "search");
            this.getRouter().getRoute("search").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            const query = decodeURIComponent(event.getParameter("arguments").query || "");
            this.getModel("search").setProperty("/query", query);
            this._run(query);
        },

        _run: async function (query) {
            const model = this.getModel("search");
            if (query.trim().length < 2) {
                model.setData({ query: query, summary: this.text("search.hint"), groups: [] });
                return;
            }
            const page = this.byId("searchPage");
            page.setBusy(true);
            try {
                const result = await this.api.get("asset-strategy-performance/search", { q: query, top: TOP });
                const bundle = this.getBundle();
                const groups = (result.groups || []).map((g) => {
                    const meta = this.meta(g.entitySet) || {};
                    const title = this.setTitle(g.entitySet);
                    return {
                        entitySet: g.entitySet,
                        total: g.total,
                        header: this.text("search.group", [title, g.total]),
                        moreText: this.text("search.more", [g.total, title]),
                        items: g.items.map((i) => ({
                            id: i.id,
                            title: i.title,
                            icon: g.icon,
                            statusText: meta.statusEnum ? this.formatter.enumText(bundle, meta.statusEnum, i.status) : "",
                            statusState: meta.statusEnum ? this.formatter.statusState(i.status, meta.statusEnum) : "None"
                        }))
                    };
                });
                model.setData({
                    query: query,
                    summary: result.total ? this.text("search.results", [result.total, query]) : this.text("search.none", [query]),
                    groups: groups
                });
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        onSearch: function (event) {
            const query = (event.getParameter("query") || "").trim();
            if (query) {
                this.getRouter().navTo("search", { query: encodeURIComponent(query) }, true);
            }
        },

        onItemPress: function (event) {
            const item = event.getSource().getBindingContext("search").getObject();
            const group = event.getSource().getParent().getBindingContext("search").getObject();
            this.getRouter().navTo("detail", { set: group.entitySet, id: encodeURIComponent(item.id) });
        },

        onShowAll: function (event) {
            const group = event.getSource().getBindingContext("search").getObject();
            const query = this.getModel("search").getProperty("/query");
            this.getRouter().navTo("list", { set: group.entitySet, "?query": { search: query } });
        }
    });
});
