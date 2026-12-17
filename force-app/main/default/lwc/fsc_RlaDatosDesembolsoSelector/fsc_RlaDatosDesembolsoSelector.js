import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDesembolsoOptions from '@salesforce/apex/FSC_DatosDesembolsoSelectorController.getDesembolsoOptions';
import saveDesembolsoFields from '@salesforce/apex/FSC_DatosDesembolsoSelectorController.saveDesembolsoFields';
import LINEA_FINANCIERA_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_lineaFinanciera__c';
import PRODUCTO_BANCO_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_productoBanco__c';
import SUB_APLICACION_FIELD from '@salesforce/schema/ResidentialLoanApplication.FSC_subAplicacion__c';

const RLA_FIELDS = [LINEA_FINANCIERA_FIELD, PRODUCTO_BANCO_FIELD, SUB_APLICACION_FIELD];

const FIELD_DEFS = [
    { key: 'lineaFinanciera', label: 'Línea Financiera', optionsKey: 'lineaFinancieraOptions' },
    { key: 'productoBanco', label: 'Producto Banco', optionsKey: 'productoBancoOptions' },
    { key: 'subAplicacion', label: 'Sub - Aplicación', optionsKey: 'subAplicacionOptions' }
];

export default class FscRlaDatosDesembolsoSelector extends LightningElement {
    @api recordId;

    isEditMode = false;
    isSaving = false;
    openDropdownKey = null;
    preventBlur = false;

    optionsByKey = {
        lineaFinancieraOptions: [],
        productoBancoOptions: [],
        subAplicacionOptions: []
    };

    savedValues = {
        lineaFinanciera: '',
        productoBanco: '',
        subAplicacion: ''
    };

    draftValues = {
        lineaFinanciera: '',
        productoBanco: '',
        subAplicacion: ''
    };

    searchTerms = {
        lineaFinanciera: '',
        productoBanco: '',
        subAplicacion: ''
    };

    @wire(getDesembolsoOptions)
    wiredOptions({ data, error }) {
        if (data) {
            this.optionsByKey = {
                lineaFinancieraOptions: data.lineaFinancieraOptions || [],
                productoBancoOptions: data.productoBancoOptions || [],
                subAplicacionOptions: data.subAplicacionOptions || []
            };
        } else if (error) {
            this.showToast('Error', this.extractErrorMessage(error, 'No se pudieron cargar las listas de desembolso.'), 'error');
        }
    }

    @wire(getRecord, { recordId: '$recordId', fields: RLA_FIELDS })
    wiredRecord({ data, error }) {
        if (data) {
            this.savedValues = {
                lineaFinanciera: getFieldValue(data, LINEA_FINANCIERA_FIELD) || '',
                productoBanco: getFieldValue(data, PRODUCTO_BANCO_FIELD) || '',
                subAplicacion: getFieldValue(data, SUB_APLICACION_FIELD) || ''
            };
            if (!this.isEditMode) {
                this.resetDraftsFromSaved();
            }
        } else if (error) {
            this.showToast('Error', this.extractErrorMessage(error, 'No se pudo cargar la información del crédito.'), 'error');
        }
    }

    get fieldCards() {
        return FIELD_DEFS.map((def) => {
            const options = this.optionsByKey[def.optionsKey] || [];
            const savedVal = this.savedValues[def.key] || '';
            const draftVal = this.draftValues[def.key] || '';
            const searchTerm = this.searchTerms[def.key] || '';
            const isOpen = this.openDropdownKey === def.key;
            const filteredOptions = this.filterOptions(options, searchTerm);

            return {
                key: def.key,
                label: def.label,
                inputId: `input-${def.key}`,
                displayValue: this.resolveLabel(options, savedVal),
                hasValue: Boolean(savedVal),
                hasDraftValue: Boolean(draftVal || searchTerm),
                searchTerm,
                isOpen,
                comboboxClass: `slds-combobox slds-dropdown-trigger slds-dropdown-trigger_click${isOpen ? ' slds-is-open' : ''}`,
                filteredOptions,
                hasFilteredOptions: filteredOptions.length > 0
            };
        });
    }

    resetDraftsFromSaved() {
        this.draftValues = { ...this.savedValues };
        this.searchTerms = {
            lineaFinanciera: this.resolveLabel(this.optionsByKey.lineaFinancieraOptions, this.savedValues.lineaFinanciera),
            productoBanco: this.resolveLabel(this.optionsByKey.productoBancoOptions, this.savedValues.productoBanco),
            subAplicacion: this.resolveLabel(this.optionsByKey.subAplicacionOptions, this.savedValues.subAplicacion)
        };
    }

    resolveLabel(options, value) {
        if (!value) {
            return '';
        }
        const match = options.find((opt) => opt.value === value);
        return match ? match.label : value;
    }

    filterOptions(options, term) {
        const cleanTerm = (term || '').trim().toLowerCase();
        if (!cleanTerm) {
            return options;
        }
        return options.filter(
            (opt) =>
                (opt.label && opt.label.toLowerCase().includes(cleanTerm)) ||
                (opt.value && opt.value.toLowerCase().includes(cleanTerm))
        );
    }

    handleStartEdit(event) {
        const fieldKey = event.currentTarget.dataset.field;
        this.resetDraftsFromSaved();
        this.isEditMode = true;
        this.openDropdownKey = fieldKey;

        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            const input = this.template.querySelector(`input[data-field="${fieldKey}"]`);
            if (input) {
                input.focus();
                input.select();
            }
        }, 0);
    }

    handleInputFocus(event) {
        const fieldKey = event.currentTarget.dataset.field;
        this.openDropdownKey = fieldKey;
    }

    handleSearchInput(event) {
        const fieldKey = event.currentTarget.dataset.field;
        const term = event.target.value;
        this.searchTerms = { ...this.searchTerms, [fieldKey]: term };
        if (!term) {
            this.draftValues = { ...this.draftValues, [fieldKey]: '' };
        }
        this.openDropdownKey = fieldKey;
    }

    handlePreventBlur(event) {
        event.preventDefault();
        this.preventBlur = true;
    }

    handleInputBlur(event) {
        const fieldKey = event.currentTarget.dataset.field;
        if (this.preventBlur) {
            this.preventBlur = false;
            return;
        }
        if (this.openDropdownKey === fieldKey) {
            this.openDropdownKey = null;
        }
        // Restore selected label if user typed partial text without picking an option
        const def = FIELD_DEFS.find((d) => d.key === fieldKey);
        const options = def ? this.optionsByKey[def.optionsKey] || [] : [];
        const currentDraft = this.draftValues[fieldKey] || '';
        this.searchTerms = {
            ...this.searchTerms,
            [fieldKey]: this.resolveLabel(options, currentDraft)
        };
    }

    handleSelectOption(event) {
        const fieldKey = event.currentTarget.dataset.field;
        const selectedValue = event.currentTarget.dataset.value;
        const def = FIELD_DEFS.find((d) => d.key === fieldKey);
        const options = def ? this.optionsByKey[def.optionsKey] || [] : [];

        this.draftValues = { ...this.draftValues, [fieldKey]: selectedValue };
        this.searchTerms = {
            ...this.searchTerms,
            [fieldKey]: this.resolveLabel(options, selectedValue)
        };
        this.openDropdownKey = null;
        this.preventBlur = false;
    }

    handleClearField(event) {
        const fieldKey = event.currentTarget.dataset.field;
        this.draftValues = { ...this.draftValues, [fieldKey]: '' };
        this.searchTerms = { ...this.searchTerms, [fieldKey]: '' };
        this.openDropdownKey = fieldKey;
        this.preventBlur = false;

        const input = this.template.querySelector(`input[data-field="${fieldKey}"]`);
        if (input) {
            input.focus();
        }
    }

    handleCancel() {
        this.isEditMode = false;
        this.openDropdownKey = null;
        this.resetDraftsFromSaved();
    }

    async handleSave() {
        this.isSaving = true;
        this.openDropdownKey = null;
        try {
            await saveDesembolsoFields({
                recordId: this.recordId,
                lineaFinanciera: this.draftValues.lineaFinanciera || null,
                productoBanco: this.draftValues.productoBanco || null,
                subAplicacion: this.draftValues.subAplicacion || null
            });

            this.savedValues = { ...this.draftValues };
            this.isEditMode = false;
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            this.showToast('Guardado', 'Datos del desembolso actualizados correctamente.', 'success');
        } catch (error) {
            this.showToast('Error al guardar', this.extractErrorMessage(error, 'No se pudieron guardar los datos.'), 'error');
        } finally {
            this.isSaving = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    extractErrorMessage(error, fallback) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        if (error && error.message) {
            return error.message;
        }
        return fallback;
    }
}
