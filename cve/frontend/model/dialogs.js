sap.ui.define([
    "sap/m/Button", "sap/m/CheckBox", "sap/m/DatePicker", "sap/m/Dialog", "sap/m/Input", "sap/m/Label",
    "sap/m/MessageBox", "sap/m/MessageStrip", "sap/m/MessageToast", "sap/m/Select", "sap/m/TextArea", "sap/ui/core/Item",
    "sap/ui/layout/form/SimpleForm", "uim/cve/model/texts"
], function (Button, CheckBox, DatePicker, Dialog, Input, Label, MessageBox, MessageStrip, MessageToast, Select, TextArea,
    Item, SimpleForm, texts) {
    "use strict";

    const message = (error) => error.message || texts.get(error.key || "errorInternal");

    function control(field, value) {
        switch (field.type) {
        case "select":
            return new Select({
                width: "100%", forceSelection: true, selectedKey: value, enabled: !field.readOnly,
                items: field.options.map((o) => new Item({ key: o.key, text: o.text }))
            });
        case "check":
            return new CheckBox({ selected: !!value, enabled: !field.readOnly });
        case "date":
            return new DatePicker({ value: value || "", valueFormat: "yyyy-MM-dd" });
        case "area":
            return new TextArea({ value: value || "", rows: 4, width: "100%" });
        default:
            return new Input({ value: value || "", type: field.type || "Text", editable: !field.readOnly });
        }
    }

    function read(c) {
        if (c instanceof Select) {
            return c.getSelectedKey();
        }
        return c instanceof CheckBox ? c.getSelected() : c.getValue();
    }

    return {
        message: message,
        showError: (error) => { MessageBox.error(message(error)); },
        toast: (key) => { MessageToast.show(texts.get(key)); },

        confirm: (text, action) => new Promise((resolve) => {
            MessageBox.confirm(text, {
                title: action,
                actions: [action, texts.get("cancel")],
                emphasizedAction: action,
                onClose: (chosen) => resolve(chosen === action)
            });
        }),

        /**
         * Form in a dialog. `save` receives the values; when it fails, the dialog stays open and shows the
         * errors at their fields. Resolves with the result of `save`, or undefined after cancelling.
         * fields: [{ name, label, type, options, required, readOnly }]
         */
        form: ({ title, fields, data, save, hint }) => new Promise((resolve) => {
            const controls = {};
            const content = [];
            fields.forEach((f) => {
                const c = controls[f.name] = control(f, (data || {})[f.name]);
                content.push(new Label({ text: texts.get(f.label || f.name), required: !!f.required, labelFor: c }), c);
            });
            const strip = new MessageStrip({ type: "Error", showIcon: true, visible: false }).addStyleClass("sapUiSmallMargin");
            const submit = async () => {
                strip.setVisible(false);
                Object.values(controls).forEach((c) => c.setValueState && c.setValueState("None"));
                dialog.setBusy(true);
                try {
                    const values = {};
                    fields.filter((f) => !f.readOnly).forEach((f) => { values[f.name] = read(controls[f.name]); });
                    result = await save(values);
                    dialog.close();
                } catch (e) {
                    strip.setText(message(e)).setVisible(true);
                    (e.details || []).forEach((d) => {
                        const c = controls[d.field];
                        if (c && c.setValueState) {
                            c.setValueState("Error").setValueStateText(d.message);
                        }
                    });
                } finally {
                    dialog.setBusy(false);
                }
            };
            let result;
            const dialog = new Dialog({
                title: title,
                contentWidth: "34rem",
                content: [strip].concat(
                    hint ? new MessageStrip({ text: hint, showIcon: true }).addStyleClass("sapUiSmallMargin") : [],
                    new SimpleForm({ editable: true, layout: "ResponsiveGridLayout", labelSpanM: 4, content: content })),
                beginButton: new Button({ text: texts.get("save"), type: "Emphasized", press: submit }),
                endButton: new Button({ text: texts.get("cancel"), press: () => dialog.close() }),
                afterClose: () => { dialog.destroy(); resolve(result); }
            });
            dialog.open();
        }),

        options: (kind, codes) => codes.map((c) => ({ key: c, text: texts.code(kind, c) }))
    };
});
