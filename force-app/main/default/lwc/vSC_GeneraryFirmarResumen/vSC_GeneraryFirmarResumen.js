import { LightningElement, api, track, wire } from 'lwc';
import { NavigationMixin } from "lightning/navigation";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import { getRecord, getFieldValue, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { refreshApex } from '@salesforce/apex';
import obtenerContentDocumentId from '@salesforce/apex/VFS_GenerarDocumentosUtility.obtenerContentDocumentId';
import GenerarURl from '@salesforce/apex/VFS_GenerarDocumentosUtility.GenerarURl';
import GenerarResumenConvenio from '@salesforce/apex/VFS_GenerarDocumentosUtility.generarPDFResumenConvenio';
import uploadDocument from '@salesforce/apex/VFS_EsignUploadDocument.uploadDocument';
import sendEnvelope from '@salesforce/apex/VFS_FirmarDocumentoUtility.sendEnvelope';
import TIPO_DOCUMENTO_FIELD from '@salesforce/schema/Account.VFS_Tipo_de_Documento__c';
import CONTRATO_FIRMADO_FIELD from '@salesforce/schema/Account.VFS_ContratoFirmadoERP__c';
import CONTRATO_FIRMADO_MANUAL_FIELD from '@salesforce/schema/Account.VFS_ContratoUnicoFirmado__c';
import registrarEnvioResumen from '@salesforce/apex/ObtenerResumenFirmadoAction.registrarEnvioFirma';
import obtenerResumenFirmado from '@salesforce/apex/ObtenerResumenFirmadoAction.ejecutar';
import { getObjectInfo } from 'lightning/uiObjectInfoApi';
import { getPicklistValues } from 'lightning/uiObjectInfoApi';
import ACCOUNT_OBJECT from '@salesforce/schema/Account';

const FIELDS = [TIPO_DOCUMENTO_FIELD, CONTRATO_FIRMADO_FIELD, CONTRATO_FIRMADO_MANUAL_FIELD];

export default class VSC_GeneraryFirmarResumen extends NavigationMixin(LightningElement) {
    @api recordId;
    @track contentDocumentId;
    @track documentUrl;
    @track isLoading = false;
    @track isDocumentLoading = false;
    @track error;
    @track errorBusquedaDocumento;
    @track errorUrlDocumento;
    @track documentoSeleccionado;
    @track tiposDocumento = [];
    @track picklistLoaded = false;

    wiredRecordResult;
    @track wiredDocumentUrlResult;
    @track wiredContentDocumentIdResult;

    // --- WIRE ADAPTERS ---
    @wire(getObjectInfo, { objectApiName: ACCOUNT_OBJECT }) objectInfo;

    @wire(getPicklistValues, {
        recordTypeId: '$objectInfo.data.defaultRecordTypeId',
        fieldApiName: TIPO_DOCUMENTO_FIELD
    })
    picklistValues({ error, data }) {
        if (data) {
            this.tiposDocumento = data.values.map(v => v.value);
            this.picklistLoaded = true;
        } else if (error) {
            this.tiposDocumento = [];
            this.error = 'Error al cargar los valores del picklist: ' + error.body?.message;
        }
    }

    @wire(getRecord, { recordId: '$recordId', fields: FIELDS })
    wiredRecord(result) {
        this.wiredRecordResult = result;
    }

    @wire(obtenerContentDocumentId, {
        titulo: '$computedNombreDocumento',
        recordId: '$recordId'
    })
    wiredContentDocumentId(result) {
        this.wiredContentDocumentIdResult = result;

        if (!this.computedNombreDocumento) {
            return;
        }

        if (result.error) {
            this.contentDocumentId = undefined;
            this.documentUrl = undefined;
            this.errorUrlDocumento = undefined;
            this.errorBusquedaDocumento =
                result.error.body?.message ||
                result.error.message ||
                'No fue posible buscar el documento.';

            this.isDocumentLoading = false;
        } else if (result.data !== undefined) {
            const nuevoId = result.data || undefined;

            if (this.contentDocumentId !== nuevoId) {
                this.documentUrl = undefined;
                this.errorUrlDocumento = undefined;
                this.isDocumentLoading = Boolean(nuevoId);
            } else if (
                !nuevoId ||
                this.documentUrl ||
                this.errorUrlDocumento
            ) {
                this.isDocumentLoading = false;
            }

            this.contentDocumentId = nuevoId;
            this.errorBusquedaDocumento = undefined;
        }
    }

    @wire(GenerarURl, {
        contentDocumentId: '$contentDocumentIdParaUrl'
    })
    wiredDocumentUrl(result) {
        this.wiredDocumentUrlResult = result;

        if (!this.contentDocumentId) {
            this.documentUrl = undefined;
            this.errorUrlDocumento = undefined;
            return;
        }

        if (result.error) {
            this.documentUrl = undefined;
            this.errorUrlDocumento =
                result.error.body?.message ||
                result.error.message ||
                'No fue posible obtener la URL del documento.';

            this.isDocumentLoading = false;
        } else if (result.data !== undefined) {
            this.documentUrl = result.data || undefined;
            this.errorUrlDocumento = undefined;
            this.isDocumentLoading = false;
        }
    }

    // --- GETTERS ---
    get computedNombreDocumento() {
        return this.documentoSeleccionado
            ? `Resumen Convenio Único ${this.documentoSeleccionado}`
            : undefined;
    }

    get contentDocumentIdParaUrl() {
        return this.contentDocumentId || undefined;
    }

    get contratoFirmadoERP() {
        return getFieldValue(this.wiredRecordResult?.data, CONTRATO_FIRMADO_FIELD) === true ||
            getFieldValue(this.wiredRecordResult?.data, CONTRATO_FIRMADO_MANUAL_FIELD) === 'Sí';
    }

    get mostrarAvisoContrato() {
        return Boolean(this.wiredRecordResult?.data) &&
            !this.contratoFirmadoERP;
    }

    get getBotonRows() {
        const rows = [];
        for (let i = 0; i < this.tiposDocumento.length; i += 3) {
            rows.push({
                key: 'row-' + i,
                items: this.tiposDocumento.slice(i, i + 3)
            });
        }
        return rows;
    }

    get mensajeError() {
        return this.error ||
            this.errorBusquedaDocumento ||
            this.errorUrlDocumento;
    }

    get estaCargando() {
        const cargandoCliente = !this.wiredRecordResult?.data &&
            !this.wiredRecordResult?.error;

        return cargandoCliente || this.isLoading || this.isDocumentLoading;
    }

    // --- EVENT HANDLERS ---
    handleSeleccionarDocumento(event) {
        if (this.estaCargando) {
            return;
        }

        const tipo = event.currentTarget.dataset.tipo;

        if (!tipo || !this.recordId) {
            return;
        }

        this.contentDocumentId = undefined;
        this.documentUrl = undefined;
        this.error = undefined;
        this.errorBusquedaDocumento = undefined;
        this.errorUrlDocumento = undefined;

        this.isDocumentLoading = true;
        this.documentoSeleccionado = tipo;
    }

    handleCambiarDocumento() {
        if (this.estaCargando) {
            return;
        }

        this.documentoSeleccionado = undefined;
        this.contentDocumentId = undefined;
        this.documentUrl = undefined;
        this.error = undefined;
        this.errorBusquedaDocumento = undefined;
        this.errorUrlDocumento = undefined;
    }

    handleGenerarOtroDocumento() {
        this.handleCambiarDocumento();
    }

    async handleGenerarDocumento() {
        if (this.estaCargando) {
            return;
        }

        this.isLoading = true;
        this.error = undefined;
        this.errorBusquedaDocumento = undefined;

        try {
            if (!this.recordId || !this.documentoSeleccionado) {
                throw new Error(
                    'Selecciona un tipo de documento antes de generarlo.'
                );
            }

            const contentDocumentId = await this.generarDocumentoApex();

            // Actualizar la búsqueda almacenada en caché.
            await this.refreshDocumentData();

            // Utilizar el ID devuelto por la generación.
            if (this.contentDocumentId !== contentDocumentId) {
                this.documentUrl = undefined;
                this.errorUrlDocumento = undefined;
                this.isDocumentLoading = true;
            }

            this.contentDocumentId = contentDocumentId;

            await this.refreshRecord();

            this.mostrarToast(
                'Éxito',
                'El documento se generó con éxito.',
                'success'
            );
        } catch (err) {
            this.error =
                err.body?.message ||
                err.message ||
                'Ocurrió un error al generar el documento.';

            this.mostrarToast('Error', this.error, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    async handleFirmarDocumento() {
        if (this.estaCargando) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        try {
            if (!this.contentDocumentId) {
                throw new Error('No se ha encontrado el ContentDocumentId.');
            }
            const fileId = await uploadDocument({ ContentDocumentId: this.contentDocumentId });
            await this.refreshRecord();
            if (!fileId.success) {
                throw new Error(fileId.message || 'Error al cargar el documento en EsignAnywhere.');
            }
            const envelopeResult = await sendEnvelope({
                fileId: fileId.fileId,
                buttonName: `Resumen Convenio Único ${this.documentoSeleccionado}`,
                recordId: this.recordId
            });
            await this.refreshRecord();
            if (!envelopeResult.success) {
                throw new Error(envelopeResult.message || 'Error al enviar el sobre para firma.');
            }
            await registrarEnvioResumen({
                contentDocumentId: this.contentDocumentId,
                envelopeId: envelopeResult.envelopeId,
                summaryTitle: this.computedNombreDocumento
            });
            this.mostrarToast('Éxito', 'El sobre fue enviado para firma correctamente.', 'success');
        } catch (err) {
            this.error = err.body?.message || err.message || 'Ocurrió un error al firmar el documento.';
            this.mostrarToast('Error', this.error, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    handleVisualizarDocumento() {
        if (this.estaCargando) {
            return;
        }
        if (this.documentUrl) {
            window.open(this.documentUrl, '_blank');
        } else {
            this.mostrarToast('Error', 'No hay documento para visualizar.', 'error');
        }
    }

    async handleObtenerResumenFirmado() {
        if (this.estaCargando) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        try {
            const result = await obtenerResumenFirmado({
                accountId: this.recordId,
                summaryTitle: this.computedNombreDocumento
            });
            this.mostrarToast(
                'Consulta de firma del resumen',
                result,
                result.includes('todavía') ? 'warning' : 'success'
            );
        } catch (err) {
            this.error = err.body?.message || err.message || 'No fue posible obtener el resumen firmado.';
            this.mostrarToast('Error', this.error, 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // --- UTILS & HELPERS ---
    async generarDocumentoApex() {
        if (!this.recordId || !this.documentoSeleccionado) {
            throw new Error(
                'Selecciona un tipo de documento y verifica que el cliente esté disponible.'
            );
        }

        const contentDocumentId = await GenerarResumenConvenio({
            recordId: this.recordId,
            tipoDocumento: this.documentoSeleccionado
        });

        if (!contentDocumentId) {
            throw new Error(
                'La generación no devolvió el ID del documento.'
            );
        }

        return contentDocumentId;
    }

    async refreshDocumentData() {
        if (
            !this.recordId ||
            !this.computedNombreDocumento ||
            !this.wiredContentDocumentIdResult
        ) {
            return;
        }

        await refreshApex(this.wiredContentDocumentIdResult);

        if (this.errorBusquedaDocumento) {
            throw new Error(this.errorBusquedaDocumento);
        }
    }

    async refreshRecord() {
        if (!this.recordId) {
            return;
        }

        await notifyRecordUpdateAvailable([
            { recordId: this.recordId }
        ]);
    }

    mostrarToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
