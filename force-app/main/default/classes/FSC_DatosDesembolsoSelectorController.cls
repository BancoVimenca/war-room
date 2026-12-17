public with sharing class FSC_DatosDesembolsoSelectorController {
    public class OptionItem {
        @AuraEnabled public String label;
        @AuraEnabled public String value;

        public OptionItem(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    public class OptionsResponse {
        @AuraEnabled public List<OptionItem> lineaFinancieraOptions;
        @AuraEnabled public List<OptionItem> productoBancoOptions;
        @AuraEnabled public List<OptionItem> subAplicacionOptions;
    }

    @AuraEnabled(cacheable=true)
    public static OptionsResponse getDesembolsoOptions() {
        OptionsResponse response = new OptionsResponse();
        response.lineaFinancieraOptions = getActivePicklistOptions(
            FSC_Solicitud_Desembolso_Prestamo__mdt.FSC_LIinea_Financiera__c.getDescribe()
        );
        response.productoBancoOptions = getActivePicklistOptions(
            FSC_Solicitud_Desembolso_Prestamo__mdt.FSC_ProductoBanco__c.getDescribe()
        );
        response.subAplicacionOptions = getActivePicklistOptions(
            FSC_Solicitud_Desembolso_Prestamo__mdt.FSC_Sub_Aplicacion__c.getDescribe()
        );
        return response;
    }

    @AuraEnabled
    public static void saveDesembolsoFields(
        Id recordId,
        String lineaFinanciera,
        String productoBanco,
        String subAplicacion
    ) {
        if (recordId == null || recordId.getSObjectType() != ResidentialLoanApplication.SObjectType) {
            throw createAuraException('No se recibió una solicitud de crédito válida.');
        }

        if (!Schema.sObjectType.ResidentialLoanApplication.isUpdateable()) {
            throw createAuraException('No tiene permisos para actualizar la solicitud de crédito.');
        }

        String cleanLinea = normalizeValue(lineaFinanciera);
        String cleanProducto = normalizeValue(productoBanco);
        String cleanSubAplicacion = normalizeValue(subAplicacion);

        validateOption(
            cleanLinea,
            getActiveValueSet(FSC_Solicitud_Desembolso_Prestamo__mdt.FSC_LIinea_Financiera__c.getDescribe()),
            'Línea Financiera'
        );
        validateOption(
            cleanProducto,
            getActiveValueSet(FSC_Solicitud_Desembolso_Prestamo__mdt.FSC_ProductoBanco__c.getDescribe()),
            'Producto Banco'
        );
        validateOption(
            cleanSubAplicacion,
            getActiveValueSet(FSC_Solicitud_Desembolso_Prestamo__mdt.FSC_Sub_Aplicacion__c.getDescribe()),
            'Sub - Aplicación'
        );

        ResidentialLoanApplication rla = new ResidentialLoanApplication(
            Id = recordId,
            FSC_lineaFinanciera__c = cleanLinea,
            FSC_productoBanco__c = cleanProducto,
            FSC_subAplicacion__c = cleanSubAplicacion
        );

        try {
            update rla;
        } catch (DmlException e) {
            throw createAuraException(e.getDmlMessage(0));
        }
    }

    private static List<OptionItem> getActivePicklistOptions(Schema.DescribeFieldResult fieldDescribe) {
        List<OptionItem> items = new List<OptionItem>();
        for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
            if (entry.isActive()) {
                items.add(new OptionItem(entry.getLabel(), entry.getValue()));
            }
        }
        return items;
    }

    private static Set<String> getActiveValueSet(Schema.DescribeFieldResult fieldDescribe) {
        Set<String> validValues = new Set<String>();
        for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
            if (entry.isActive()) {
                validValues.add(entry.getValue());
            }
        }
        return validValues;
    }

    private static String normalizeValue(String value) {
        return String.isBlank(value) ? null : value.trim();
    }

    private static void validateOption(String value, Set<String> validValues, String fieldLabel) {
        if (value != null && !validValues.contains(value)) {
            throw createAuraException(
                'El valor seleccionado para ' + fieldLabel + ' no es válido en el catálogo de desembolso.'
            );
        }
    }

    private static AuraHandledException createAuraException(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}
