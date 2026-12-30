// SOL-0536: Script idempotente post-despliegue de inicialización de Catálogo Documental
// 1. Clasifica FSC_AreaRevisora__c = 'Legal' en los ítems de Documentos para desembolso que pertenecen al Área Legal.
// 2. Provisiona los 3 ítems de 'Documentos de Banca Seguro' para Hipotecario, Vehicular y Consumo con Garantía Hipotecaria.

List<FSC_ChecklistDocumentos__c> desembolsoDocs = [
    SELECT Id, FSC_NombreDelDocumento__c, FSC_AreaRevisora__c
    FROM FSC_ChecklistDocumentos__c
    WHERE FSC_CategoriaDelDocumento__c = 'Documentos para desembolso'
];

List<FSC_ChecklistDocumentos__c> toUpdate = new List<FSC_ChecklistDocumentos__c>();
for (FSC_ChecklistDocumentos__c doc : desembolsoDocs) {
    String norm = (doc.FSC_NombreDelDocumento__c == null ? '' : doc.FSC_NombreDelDocumento__c.toUpperCase())
        .replace('Á', 'A').replace('É', 'E').replace('Í', 'I').replace('Ó', 'O').replace('Ú', 'U');
    Boolean esNoLegal = norm.contains('AUTORIZACION DE DEBITO') ||
        norm.contains('SEGURO DE VIDA') ||
        norm.contains('SEGURO DE VEHICULO') ||
        norm.contains('APROBACION DEL SEGURO');
    Boolean esLegal = !esNoLegal && (
        norm.contains('PAGARE') ||
        norm.contains('CONTRATO') ||
        norm.contains('PIGNORACION') ||
        norm.contains('TITULO') ||
        norm.contains('ACREEDOR') ||
        norm.contains('ESTADO JURIDICO') ||
        norm.contains('IMPUESTO A LA PROPIEDAD') ||
        norm.contains('(IPI)') ||
        norm.contains('CANCELACION DE HIPOTECA') ||
        norm.contains('DEUDA DE OTRO BANCO') ||
        norm.contains('BAJO COSTO') ||
        norm.contains('ACTA DE ASAMBLEA') ||
        norm.contains('MATRICULA ORIGINAL') ||
        norm.contains('CERTIFICADO DE DEPOSITO')
    );
    String targetArea = esLegal ? 'Legal' : 'Control de Documentos';
    if (doc.FSC_AreaRevisora__c != targetArea) {
        doc.FSC_AreaRevisora__c = targetArea;
        toUpdate.add(doc);
    }
}
if (!toUpdate.isEmpty()) {
    update toUpdate;
}
System.debug('SOL-0536: Documentos de desembolso actualizados en FSC_AreaRevisora__c = ' + toUpdate.size());

FSC_BancaSeguroLegalParaleloService.asegurarCatalogoBancaSeguroGlobal();
System.debug('SOL-0536: Catálogo de Documentos de Banca Seguro verificado/inicializado.');
