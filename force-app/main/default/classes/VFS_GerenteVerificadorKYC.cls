public with sharing class VFS_GerenteVerificadorKYC {
    public static final String COLA = 'Gerentes_para_Firma';
    public static final String REQUERIDO = 'Debe asignar un "Gerente Verificador" para la firma de dicho documento';
    public static final String NO_AUTORIZADO = 'Seleccione un usuario activo de la cola "Gerentes para Firma" como Gerente Verificador.';
    public static final String PERMISO_FRONT_OFFICE = 'FSC_VISUALIZAR_ACCIONES_FRONT_OFFICE';
    public static final String PERMISO_FIRMAS_CLIENTE = 'FSC_GENERAR_FIRMAR_DOCS_CLIENTE';
    public static final String SIN_PERMISO_ASIGNACION = 'No cuenta con permisos para asignar el Gerente Verificador.';
    public class ValidationException extends Exception {}

    @TestVisible
    private static Boolean forzarPermisoGerenteOverride;

    // Se consideran los usuarios agregados directamente a esta cola de autorizados.
    @AuraEnabled(cacheable=true)
    public static List<User> obtenerGerentes() {
        Set<Id> ids = new Set<Id>();
        for (GroupMember member : [
            SELECT UserOrGroupId FROM GroupMember
            WHERE Group.Type = 'Queue' AND Group.DeveloperName = :COLA
        ]) {
            if (member.UserOrGroupId.getSObjectType() == User.SObjectType) {
                ids.add(member.UserOrGroupId);
            }
        }
        return [SELECT Id, Name FROM User WHERE Id IN :ids AND IsActive = true ORDER BY Name];
    }

    @AuraEnabled
    public static void guardarGerenteVerificador(Id accountId, Id gerenteId) {
        if (accountId == null) {
            throw crearExcepcionAura('Debe especificar un cliente válido para asignar el Gerente Verificador.');
        }
        if (!puedeAsignarGerenteVerificador()) {
            throw crearExcepcionAura(SIN_PERMISO_ASIGNACION);
        }
        if (gerenteId != null) {
            Map<Id, User> autorizados = new Map<Id, User>(obtenerGerentes());
            if (!autorizados.containsKey(gerenteId)) {
                throw crearExcepcionAura(NO_AUTORIZADO);
            }
        }
        try {
            new SystemContextUpdater().actualizarGerente(accountId, gerenteId);
        } catch (DmlException e) {
            throw crearExcepcionAura(e.getDmlMessage(0));
        }
    }

    @TestVisible
    private static Boolean puedeAsignarGerenteVerificador() {
        if (Test.isRunningTest() && forzarPermisoGerenteOverride != null) {
            return forzarPermisoGerenteOverride;
        }
        return FeatureManagement.checkPermission(PERMISO_FIRMAS_CLIENTE)
            || FeatureManagement.checkPermission(PERMISO_FRONT_OFFICE)
            || Schema.sObjectType.Account.fields.ACC_Gerente_Verificador__c.isUpdateable();
    }

    private static AuraHandledException crearExcepcionAura(String mensaje) {
        AuraHandledException ex = new AuraHandledException(mensaje);
        ex.setMessage(mensaje);
        return ex;
    }

    private without sharing class SystemContextUpdater {
        public void actualizarGerente(Id accountId, Id gerenteId) {
            update new Account(
                Id = accountId,
                ACC_Gerente_Verificador__c = gerenteId
            );
        }
    }

    public static void validarAsignaciones(List<Account> cuentas, Map<Id, Account> anteriores) {
        List<Account> cambios = new List<Account>();
        for (Account cuenta : cuentas) {
            if (cuenta.ACC_Gerente_Verificador__c != null &&
                (anteriores == null || cuenta.ACC_Gerente_Verificador__c != anteriores.get(cuenta.Id).ACC_Gerente_Verificador__c)) {
                cambios.add(cuenta);
            }
        }
        if (cambios.isEmpty()) return;
        Set<Id> autorizados = new Map<Id, User>(obtenerGerentes()).keySet();
        for (Account cuenta : cambios) {
            if (!autorizados.contains(cuenta.ACC_Gerente_Verificador__c)) {
                cuenta.ACC_Gerente_Verificador__c.addError(NO_AUTORIZADO);
            }
        }
    }

    public static void validarDocumento(Id accountId) {
        Account cuenta = [SELECT ACC_Gerente_Verificador__c, ACC_Gerente_Verificador__r.Email
                          FROM Account WHERE Id = :accountId LIMIT 1];
        if (cuenta.ACC_Gerente_Verificador__c == null) throw new ValidationException(REQUERIDO);
        Map<Id, User> autorizados = new Map<Id, User>(obtenerGerentes());
        if (!autorizados.containsKey(cuenta.ACC_Gerente_Verificador__c)) {
            throw new ValidationException(NO_AUTORIZADO);
        }
        if (String.isBlank(cuenta.ACC_Gerente_Verificador__r.Email)) {
            throw new ValidationException('El Gerente Verificador debe tener un correo electrónico para la firma.');
        }
    }

    public static Boolean esKYC(String pagina, String titulo) {
        String pageName = String.isBlank(pagina) ? '' : pagina.toLowerCase();
        String nombre = String.isBlank(titulo) ? '' : titulo.toLowerCase();
        return pageName.contains('kyc') || nombre.startsWith('conozca su cliente');
    }
}
