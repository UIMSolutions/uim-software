sap.ui.define([
    "sap/ui/model/json/JSONModel",
    "sap/ui/Device",
    "sap/base/i18n/Localization",
    "sap/ui/core/Theming"
], function (JSONModel, Device, Localization, Theming) {
    "use strict";

    return {
        createDeviceModel: function () {
            var model = new JSONModel(Device);
            model.setDefaultBindingMode("OneWay");
            return model;
        },

        /** Authentication state, permissions and personalization. */
        createSessionModel: function () {
            return new JSONModel({
                authenticated: false,
                user: { displayName: "", username: "", tenant: "", roles: [], initials: "" },
                permissions: { read: false, write: false, admin: false },
                authConfig: { mode: "local", localLogin: true, xsuaaLogin: false },
                language: Localization.getLanguage().substring(0, 2),
                theme: Theming.getTheme()
            });
        },

        /** View state shared by the shell (navigation, busy). */
        createUiModel: function () {
            return new JSONModel({ sideExpanded: !Device.system.phone, navKey: "overview", busy: false });
        }
    };
});
