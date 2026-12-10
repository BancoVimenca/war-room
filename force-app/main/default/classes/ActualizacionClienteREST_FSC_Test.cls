@SuppressWarnings('PMD')
@isTest
public with sharing class ActualizacionClienteREST_FSC_Test {

    @isTest
    public static void testPut_ActualizacionExitosaOwner(){
        // Obtener usuario activo existente para la prueba
        User ejecutivo = [SELECT Id, Email FROM User WHERE IsActive = true AND Email != null AND UserType = 'Standard' LIMIT 1];

        // Crear cuenta de prueba
        Account acc = new Account(
            RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
                .get('Personas_Juridicas').getRecordTypeId(),
            Name = 'Empresa Test Actualizacion REST',
            ACC_CIF__c = 'CIFTEST999'
        );
        insert acc;

        // Probar envío con correo en MAYÚSCULAS para validar insensibilidad a mayúsculas/minúsculas
        List<ActualizacionClienteREST_FSC.ClienteDTO> listClientes = new List<ActualizacionClienteREST_FSC.ClienteDTO>();
        ActualizacionClienteREST_FSC.ClienteDTO cliente = new ActualizacionClienteREST_FSC.ClienteDTO();
        cliente.CIF         = 'CIFTEST999';
        cliente.estado      = 'ACTIVO';
        cliente.segmento    = '99';
        cliente.ejecutivo   = ejecutivo.Email.toUpperCase(); // MAYÚSCULAS para probar insensibilidad
        listClientes.add(cliente);

        RestRequest request = new RestRequest();
        request.requestURI  = URL.getOrgDomainUrl() + '/services/apexrest/Account/actualizacionCliente';
        request.httpMethod  = 'PUT';
        request.requestBody = Blob.valueOf(JSON.serialize(listClientes));

        RestResponse res    = new RestResponse();
        RestContext.request = request;
        RestContext.response= res;

        Test.startTest();
        ActualizacionClienteREST_FSC.doPut();
        Test.stopTest();

        String bodyStr = res.responseBody != null ? res.responseBody.toString() : '';
        System.debug('TEST_DEBUG_RESPONSE: ' + bodyStr);
        System.assertEquals(200, res.statusCode, 'El status debe ser 200 Success. Error devuelto: ' + bodyStr);

        Account accUpdated = [SELECT Id, OwnerId, ACC_Estado__c, FinServ__Status__c, ACC_Segmento__c, ACC_Ejecutivo__c FROM Account WHERE Id = :acc.Id];
        System.assertEquals(ejecutivo.Id, accUpdated.OwnerId, 'El OwnerId debe haberse actualizado al usuario correspondiente');
        System.assertEquals('ACTIVO', accUpdated.ACC_Estado__c, 'ACC_Estado__c debe actualizarse a ACTIVO');
        System.assertEquals('ACTIVO', accUpdated.FinServ__Status__c, 'FinServ__Status__c debe sincronizarse a ACTIVO');
        System.assertEquals(null, accUpdated.ACC_Ejecutivo__c, 'No debe haber modificado ACC_Ejecutivo__c (Ejecutivo SIEBEL)');
    }

    @isTest
    public static void testPut_EjecutivoNoExiste(){
        Account acc = new Account(
            Name = 'Empresa Test 2',
            ACC_CIF__c = 'CIFTEST888'
        );
        insert acc;

        List<ActualizacionClienteREST_FSC.ClienteDTO> listClientes = new List<ActualizacionClienteREST_FSC.ClienteDTO>();
        ActualizacionClienteREST_FSC.ClienteDTO cliente = new ActualizacionClienteREST_FSC.ClienteDTO();
        cliente.CIF         = 'CIFTEST888';
        cliente.ejecutivo   = 'NOEXISTE@INEXISTENTE.COM';
        listClientes.add(cliente);

        RestRequest request = new RestRequest();
        request.requestURI  = URL.getOrgDomainUrl() + '/services/apexrest/Account/actualizacionCliente';
        request.httpMethod  = 'PUT';
        request.requestBody = Blob.valueOf(JSON.serialize(listClientes));

        RestResponse res    = new RestResponse();
        RestContext.request = request;
        RestContext.response= res;

        Test.startTest();
        ActualizacionClienteREST_FSC.doPut();
        Test.stopTest();

        System.assertEquals(202, res.statusCode, 'Debe retornar 202 con advertencias');
    }

    @isTest
    public static void testPut_CifNoExiste(){
        List<ActualizacionClienteREST_FSC.ClienteDTO> listClientes = new List<ActualizacionClienteREST_FSC.ClienteDTO>();
        ActualizacionClienteREST_FSC.ClienteDTO cliente = new ActualizacionClienteREST_FSC.ClienteDTO();
        cliente.CIF = 'CIF_FANTASMA_000';
        listClientes.add(cliente);

        RestRequest request = new RestRequest();
        request.requestURI  = URL.getOrgDomainUrl() + '/services/apexrest/Account/actualizacionCliente';
        request.httpMethod  = 'PUT';
        request.requestBody = Blob.valueOf(JSON.serialize(listClientes));

        RestResponse res    = new RestResponse();
        RestContext.request = request;
        RestContext.response= res;

        Test.startTest();
        ActualizacionClienteREST_FSC.doPut();
        Test.stopTest();

        System.assertEquals(404, res.statusCode, 'Debe retornar 404 Not Found');
    }
}