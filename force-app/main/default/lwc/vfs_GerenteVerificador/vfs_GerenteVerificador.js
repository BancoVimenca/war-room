import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import obtenerGerentes from '@salesforce/apex/VFS_GerenteVerificadorKYC.obtenerGerentes';
import guardarGerenteVerificador from '@salesforce/apex/VFS_GerenteVerificadorKYC.guardarGerenteVerificador';
import GERENTE from '@salesforce/schema/Account.ACC_Gerente_Verificador__c';

export default class VfsGerenteVerificador extends LightningElement {
    @api recordId;
    seleccion = '';
    opciones = [];
    error;
    guardando = false;
    cuentaCargada = false;
    gerentesResult;

    @wire(getRecord, { recordId: '$recordId', fields: [GERENTE] })
    cuenta({ data, error }) {
        if (data) {
            this.seleccion = getFieldValue(data, GERENTE) || '';
            this.cuentaCargada = true;
        }
        if (error) this.error = this.mensaje(error);
    }

    @wire(obtenerGerentes)
    gerentes(result) {
        this.gerentesResult = result;
        if (result.data) {
            this.opciones = [{ label: '-- Sin asignar --', value: '' },
                ...result.data.map(user => ({ label: user.Name, value: user.Id }))];
        }
        if (result.error) this.error = this.mensaje(result.error);
    }

    get sinGerentes() { return this.opciones.length === 1; }
    get deshabilitado() { return this.guardando || !this.cuentaCargada || this.opciones.length === 0; }
    get asignacionNoDisponible() {
        return this.seleccion && this.opciones.length > 0 &&
            !this.opciones.some(option => option.value === this.seleccion);
    }
    cambiar(event) { this.seleccion = event.detail.value; }
    async actualizar() {
        try {
            await refreshApex(this.gerentesResult);
        } catch (error) {
            this.error = this.mensaje(error);
        }
    }
    async guardar() {
        this.guardando = true;
        this.error = undefined;
        try {
            await guardarGerenteVerificador({
                accountId: this.recordId,
                gerenteId: this.seleccion || null
            });
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            this.dispatchEvent(new ShowToastEvent({ title: 'Gerente Verificador', message: 'Asignación guardada.', variant: 'success' }));
        } catch (error) {
            this.error = this.mensaje(error);
        } finally {
            this.guardando = false;
        }
    }
    mensaje(error) {
        const fieldErrors = error.body?.output?.fieldErrors;
        return (fieldErrors && Object.values(fieldErrors).flat().map(item => item.message).join(' ')) ||
            error.body?.message || error.message || 'No se pudo guardar el Gerente Verificador.';
    }
}
