@IsTest
public class VFS_GerenteVerificadorKYCTest {
    // Configuración reutilizada por las pruebas de documentos y sobres.
    public static Id configurarCola() {
        Id gerenteId = UserInfo.getUserId();
        System.runAs(new User(Id = gerenteId)) {
            List<Group> colas = [SELECT Id FROM Group WHERE DeveloperName = 'Gerentes_para_Firma' AND Type = 'Queue'];
            Group cola;
            if (colas.isEmpty()) {
                cola = new Group(Name = 'Gerentes para Firma', DeveloperName = 'Gerentes_para_Firma', Type = 'Queue');
                insert cola;
            } else {
                cola = colas[0];
            }
            if ([SELECT COUNT() FROM GroupMember WHERE GroupId = :cola.Id AND UserOrGroupId = :gerenteId] == 0) {
                insert new GroupMember(GroupId = cola.Id, UserOrGroupId = gerenteId);
            }
        }
        return gerenteId;
    }

    public static Id gerenteId() {
        return UserInfo.getUserId();
    }

    @TestSetup
    static void datos() {
        Id gerente = configurarCola();
        System.runAs(new User(Id = UserInfo.getUserId())) {
            Test.setMock(HttpCalloutMock.class, new INT007TestMock('PF'));
            Account cuenta = new Account(
                RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId(),
                FirstName = 'Cliente', LastName = 'Prueba Gerente',
                ACC_TipoIdentificacion__c = 'Cédula', ACC_NumIdentificacion__c = '00108803999',
                ACC_Gerente_Verificador__c = gerente
            );
            insert cuenta;
            insert new ContactPointEmail(ParentId = cuenta.Id, EmailAddress = 'cliente@example.com', IsPrimary = true);
        }
    }

    private static Account cuenta() {
        return [SELECT Id, OwnerId, ACC_Gerente_Verificador__c FROM Account WHERE LastName = 'Prueba Gerente' LIMIT 1];
    }

    @IsTest
    static void soloMiembrosActivosYValidacionMasiva() {
        Id gerente = gerenteId();
        System.assert(new Map<Id, User>(VFS_GerenteVerificadorKYC.obtenerGerentes()).containsKey(gerente), 'El gerente autorizado debe estar en la cola');
        Id noAutorizado = [SELECT Id FROM User WHERE Id != :gerente LIMIT 1].Id;
        List<Account> cuentas = new List<Account>();
        for (Integer i = 0; i < 200; i++) cuentas.add(new Account(ACC_Gerente_Verificador__c = gerente));
        cuentas.add(new Account(ACC_Gerente_Verificador__c = noAutorizado));
        Integer queries = Limits.getQueries();
        VFS_GerenteVerificadorKYC.validarAsignaciones(cuentas, null);
        System.assertEquals(2, Limits.getQueries() - queries);
        System.assert(!cuentas[0].hasErrors());
        System.assert(cuentas[200].hasErrors());
        System.assertEquals(VFS_GerenteVerificadorKYC.NO_AUTORIZADO, cuentas[200].getErrors()[0].getMessage());
    }

    @IsTest
    static void rechazaGuardarUsuarioFueraDeCola() {
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PF'));
        Account cliente = cuenta();
        Id gerente = gerenteId();
        cliente.ACC_Gerente_Verificador__c = [SELECT Id FROM User WHERE Id != :gerente LIMIT 1].Id;
        Database.SaveResult result = Database.update(cliente, false);
        System.assert(!result.isSuccess());
        System.assert(result.getErrors()[0].getMessage().contains('Gerentes para Firma'));
    }

    @IsTest
    static void campoOpcionalYMensajeAlGenerarOEnviar() {
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PF'));
        Account cliente = cuenta();
        cliente.ACC_Gerente_Verificador__c = null;
        update cliente;
        try {
            VFS_nKYCEnvelope.CreateSigns(cliente.Id);
            System.assert(false, 'Debe bloquear el envío');
        } catch (AuraHandledException e) {
            System.assertEquals(VFS_GerenteVerificadorKYC.REQUERIDO, e.getMessage());
        }
    }

    @IsTest
    static void generaYEnviaAlGerenteSinCambiarEjecutivo() {
        Account cliente = cuenta();
        VFS_GerenteVerificadorKYC.validarDocumento(cliente.Id);
        List<VFS_EsignSendingEnvelope.EnvelopeAction> actions = VFS_nKYCEnvelope.CreateSigns(cliente.Id);
        String ejecutivo = [SELECT Email FROM User WHERE Id = :cliente.OwnerId].Email;
        Id gerente = gerenteId();
        String correoGerente = [SELECT Email FROM User WHERE Id = :gerente].Email;
        System.assertEquals(ejecutivo, actions[1].Sign.RecipientConfiguration.ContactInformation.Email);
        System.assertEquals(correoGerente, actions[2].Sign.RecipientConfiguration.ContactInformation.Email);
        System.assertEquals(correoGerente, actions[5].SendCopy.RecipientConfiguration.ContactInformation.Email);
        Id documento = VFS_GenerarDocumentosUtility.generarPDFyContentDocument('VFS_KYCFisica', cliente.Id, 'Conozca su cliente persona física');
        System.assertNotEquals(null, documento);
    }

    @IsTest
    static void rechazaAsignacionDeGerenteFueraDeCola() {
        Id gerente = gerenteId();
        Id noAutorizado = [SELECT Id FROM User WHERE Id != :gerente LIMIT 1].Id;
        Account cambio = new Account(ACC_Gerente_Verificador__c = noAutorizado);
        VFS_GerenteVerificadorKYC.validarAsignaciones(new List<Account>{cambio}, null);
        System.assert(cambio.hasErrors(), 'Debe rechazar un usuario fuera de la cola');
        System.assertEquals(VFS_GerenteVerificadorKYC.NO_AUTORIZADO, cambio.getErrors()[0].getMessage());
    }

    @IsTest
    static void obtenerGerentesSoloIncluyeActivos() {
        Set<Id> ids = new Map<Id, User>(VFS_GerenteVerificadorKYC.obtenerGerentes()).keySet();
        System.assert(ids.contains(gerenteId()), 'Debe incluir al miembro activo de prueba');
        System.assertEquals(0, [SELECT COUNT() FROM User WHERE Id IN :ids AND IsActive = false],
            'No debe devolver usuarios inactivos');
    }

    @IsTest
    static void nombrePDFSinCambiarPaginas() {
        VFS_KYCVerificadorPDF controller = new VFS_KYCVerificadorPDF();
        System.assertEquals('', controller.getGerenteVerificador());
        controller.cuentaKYC = new Account();
        System.assertEquals('', controller.getGerenteVerificador());
        controller.cuentaKYC = cuenta();
        Id gerente = gerenteId();
        String gerenteNombre = [SELECT Name FROM User WHERE Id = :gerente].Name;
        System.assertEquals(gerenteNombre, controller.getGerenteVerificador());
        Integer queries = Limits.getQueries();
        System.assertEquals(gerenteNombre, controller.getGerenteVerificador());
        System.assertEquals(queries, Limits.getQueries());
    }

    @IsTest
    static void nKycJuridicoSinAARInformaFaltaDeFirmante() {
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PJ'));
        Id gerente = gerenteId();
        Account empresa = new Account(
            Name = 'Empresa KYC Sin AAR',
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('IndustriesBusiness').getRecordTypeId(),
            ACC_Gerente_Verificador__c = gerente
        );
        insert empresa;
        Test.startTest();
        try {
            VFS_nKYCEnvelope.CreateSigns(empresa.Id);
            System.assert(false, 'Debe exigir al menos un firmante AAR para KYC jurídico');
        } catch (AuraHandledException ex) {
            System.assert(ex.getMessage().contains('firmantes autorizados'), ex.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void nKycJuridicoSeleccionaFirmanteAARConEmail() {
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PJ'));
        Id gerente = gerenteId();
        Account empresa = new Account(
            Name = 'Empresa KYC Con AAR',
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('IndustriesBusiness').getRecordTypeId(),
            ACC_Gerente_Verificador__c = gerente
        );
        insert empresa;
        Account firmante = new Account(
            FirstName = 'Firmante', LastName = 'KYC',
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('PersonAccount').getRecordTypeId()
        );
        insert firmante;
        insert new ContactPointEmail(
            ParentId = firmante.Id, IsPrimary = true,
            EmailAddress = 'firmante.kyc@example.com'
        );
        Id roleRt = Schema.SObjectType.FinServ__ReciprocalRole__c
            .getRecordTypeInfosByDeveloperName().get('AccountRole').getRecordTypeId();
        FinServ__ReciprocalRole__c rol = new FinServ__ReciprocalRole__c(
            Name = 'Firmante KYC Test', FinServ__InverseRole__c = 'Empresa Representada',
            FinServ__RelationshipType__c = 'All',
            FinServ__CreateInverseRole__c = false, RecordTypeId = roleRt
        );
        insert rol;
        insert new FinServ__AccountAccountRelation__c(
            FinServ__Account__c = empresa.Id, FinServ__RelatedAccount__c = firmante.Id,
            FinServ__Role__c = rol.Id, FinServ__Active__c = true,
            AAR_FirmanteConozcaCliente__c = true, AAR_Porcentaje__c = 60
        );
        Test.startTest();
        List<VFS_EsignSendingEnvelope.EnvelopeAction> acciones =
            VFS_nKYCEnvelope.CreateSigns(empresa.Id);
        Test.stopTest();
        Boolean encontroFirmante = false;
        for (VFS_EsignSendingEnvelope.EnvelopeAction accion : acciones) {
            if (accion.Sign != null &&
                accion.Sign.RecipientConfiguration.ContactInformation.Email == 'firmante.kyc@example.com') {
                encontroFirmante = true;
            }
        }
        System.assert(encontroFirmante, 'Debe firmar el participante autorizado de AAR');
    }

    @IsTest
    static void nKycHelpersCorreosYDestinatarios() {
        System.assertEquals(0, VFS_nKYCEnvelope.obtenerCorreosPrincipalesPorCuentas(null).size());
        System.assertEquals(null, VFS_nKYCEnvelope.seleccionarCorreo(null, null));
        System.assertEquals(null, VFS_nKYCEnvelope.seleccionarCorreo(new List<ContactPointEmail>(), null));
        try {
            VFS_nKYCEnvelope.obtenerCorreoPrincipal(null);
            System.assert(false, 'No debe aceptar cuenta nula');
        } catch (VFS_nKYCEnvelope.VFS_KYCEnvelopeException ex) {
            System.assert(ex.getMessage().contains('cuenta vacía'));
        }
        try {
            VFS_nKYCEnvelope.validarEmailRequerido(null, 'Verificador');
            System.assert(false, 'No debe aceptar correo nulo');
        } catch (VFS_nKYCEnvelope.VFS_KYCEnvelopeException ex) {
            System.assert(ex.getMessage().contains('Verificador'));
        }
        VFS_nKYCEnvelope.validarEmailRequerido('prueba@example.com', 'Verificador');
        VFS_EsignSendingEnvelope.EnvelopeAction copia = VFS_nKYCEnvelope.createSendCopyAction(
            'prueba@example.com', 'Prueba', 'KYC', 'es_DO');
        System.assertEquals('en', copia.SendCopy.RecipientConfiguration.ContactInformation.LanguageCode);
        List<ContactPointEmail> correos = new List<ContactPointEmail>{
            new ContactPointEmail(IsPrimary = false, EmailAddress = 'alternativo@example.com'),
            new ContactPointEmail(IsPrimary = true, EmailAddress = 'primario@example.com')
        };
        System.assertEquals('primario@example.com', VFS_nKYCEnvelope.seleccionarCorreo(correos, new Account()));
        correos.remove(1);
        System.assertEquals('alternativo@example.com', VFS_nKYCEnvelope.seleccionarCorreo(correos, new Account()));
    }

    @IsTest
    static void otrosDocumentosNoRequierenGerente() {
        System.assert(VFS_GerenteVerificadorKYC.esKYC('VFS_KYCJuridica', null));
        System.assert(VFS_GerenteVerificadorKYC.esKYC('OtraPagina', 'Conozca su cliente persona física'));
        System.assert(!VFS_GerenteVerificadorKYC.esKYC(null, 'Contrato único'));
        Account vacia = new Account();
        VFS_GerenteVerificadorKYC.validarAsignaciones(new List<Account>{vacia}, null);
        System.assert(!vacia.hasErrors());
    }

    @IsTest
    static void guardarGerenteVerificadorActualizaYValidaReglas() {
        Test.setMock(HttpCalloutMock.class, new INT007TestMock('PF'));
        Account cliente = cuenta();
        Id gerente = gerenteId();
        Id noAutorizado = [SELECT Id FROM User WHERE Id != :gerente AND IsActive = true LIMIT 1].Id;

        Test.startTest();
        // Desasignar y volver a asignar gerente autorizado
        VFS_GerenteVerificadorKYC.guardarGerenteVerificador(cliente.Id, null);
        System.assertEquals(null, [SELECT ACC_Gerente_Verificador__c FROM Account WHERE Id = :cliente.Id].ACC_Gerente_Verificador__c);

        VFS_GerenteVerificadorKYC.guardarGerenteVerificador(cliente.Id, gerente);
        System.assertEquals(gerente, [SELECT ACC_Gerente_Verificador__c FROM Account WHERE Id = :cliente.Id].ACC_Gerente_Verificador__c);

        // Validar bloqueo con cuenta nula
        try {
            VFS_GerenteVerificadorKYC.guardarGerenteVerificador(null, gerente);
            System.assert(false, 'Debe rechazar cuenta nula');
        } catch (AuraHandledException ex) {
            System.assert(ex.getMessage().contains('cliente válido'), ex.getMessage());
        }

        // Validar bloqueo de usuario fuera de cola
        try {
            VFS_GerenteVerificadorKYC.guardarGerenteVerificador(cliente.Id, noAutorizado);
            System.assert(false, 'Debe rechazar usuario fuera de la cola Gerentes para Firma');
        } catch (AuraHandledException ex) {
            System.assertEquals(VFS_GerenteVerificadorKYC.NO_AUTORIZADO, ex.getMessage());
        }

        // Validar bloqueo cuando no cuenta con permiso de asignación
        VFS_GerenteVerificadorKYC.forzarPermisoGerenteOverride = false;
        try {
            VFS_GerenteVerificadorKYC.guardarGerenteVerificador(cliente.Id, gerente);
            System.assert(false, 'Debe rechazar si no tiene permiso');
        } catch (AuraHandledException ex) {
            System.assertEquals(VFS_GerenteVerificadorKYC.SIN_PERMISO_ASIGNACION, ex.getMessage());
        } finally {
            VFS_GerenteVerificadorKYC.forzarPermisoGerenteOverride = null;
        }
        Test.stopTest();
    }
}