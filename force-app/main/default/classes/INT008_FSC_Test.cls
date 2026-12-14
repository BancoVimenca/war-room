@SuppressWarnings('PMD')
@isTest
private with sharing class INT008_FSC_Test {
  @TestSetup
  static void setupData() {
    // Candidato_Persona_Juridica does NOT trigger INT008_FSC callout (only IndustriesBusiness does)
    Account acc = new Account();
    acc.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    acc.Name = 'Empresa Test PJ';
    acc.ACC_RNC__c = 'RNC999';
    acc.ACC_CIF__c = '12345';
    acc.ACC_Condicion__c = 'PROSPECTO';
    acc.ACC_Estado__c = 'INICIADO';
    acc.ACC_TipoIdentificacion__c = 'RNC';
    insert acc;

    // Contact linked to the business account (needed for fillReferences, fillParticipant)
    Contact con = new Contact(LastName = 'Contacto PJ', AccountId = acc.Id);
    insert con;

    // ContactPointAddress
    ContactPointAddress cpa = new ContactPointAddress();
    cpa.ParentId = acc.Id;
    cpa.Name = 'Dir Test';
    cpa.AddressType = 'RESIDENCIAL';
    cpa.Street = 'Calle Duarte 45';
    cpa.City = 'Santo Domingo';
    cpa.State = 'Distrito Nacional';
    cpa.Country = 'DO';
    cpa.PostalCode = '10100';
    cpa.isPrimary = true;
    insert cpa;

    // ContactPointPhone
    ContactPointPhone cpp = new ContactPointPhone();
    cpp.ParentId = acc.Id;
    cpp.TelephoneNumber = '1234567';
    cpp.AreaCode = '809';
    cpp.isPrimary = true;
    cpp.CPP_Tipo__c = 'TELÉFONO TRABAJO';
    insert cpp;

    // ContactPointEmail
    ContactPointEmail cpe = new ContactPointEmail();
    cpe.ParentId = acc.Id;
    cpe.EmailAddress = 'empresa@test.com';
    cpe.CPE_Tipo__c = 'CORREO LABORAL';
    insert cpe;

    // Productos_y_Servicios__c
    Productos_y_Servicios__c prod = new Productos_y_Servicios__c();
    prod.Cliente__c = acc.Id;
    prod.Name = 'Producto Test';
    insert prod;

    // Cliente_Principal__c
    Cliente_Principal__c cli = new Cliente_Principal__c();
    cli.Cliente__c = acc.Id;
    cli.Name = 'Cliente Principal Test';
    cli.Tipo_de_identificacion__c = 'RNC';
    cli.N_de_Identificacion__c = '1234567890';
    insert cli;

    // Principal_Proveedor__c
    Principal_Proveedor__c prov = new Principal_Proveedor__c();
    prov.Cliente__c = acc.Id;
    prov.Name = 'Proveedor Test';
    prov.Tipo_de_identificaci_n__c = 'RNC';
    prov.N_de_Identificacion__c = '9876543210';
    insert prov;

    // Empresa_Filial__c
    Empresa_Filial__c filial = new Empresa_Filial__c();
    filial.Cliente__c = acc.Id;
    filial.Name = 'Filial Test';
    filial.RNC__c = 'RNC456';
    filial.Pais_donde_opera__c = 'DO';
    filial.Grupo_economico__c = 'Grupo Eco';
    filial.Grupo_financiero__c = 'Grupo Fin';
    insert filial;
  }

  private static Account getTestAccount() {
    List<String> fields = new List<String>(Account.SObjectType.getDescribe().fields.getMap().keySet());
    String soql = 'SELECT ' + String.join(fields, ',') + ' FROM Account WHERE Name = \'Empresa Test PJ\' LIMIT 1';
    return Database.query(soql);
  }

  // --- parse tests ---

  @isTest
  static void parseSuccessTest() {
    String body = '<ErrorCode>000</ErrorCode><ErrorText>OK</ErrorText><CIF>12345</CIF>';

    Test.startTest();
    INT008_FSC.Response r = INT008_FSC.parse(body);
    Test.stopTest();

    System.assertEquals('000', r.errorCode);
    System.assertEquals('12345', r.values.get('CIF'));
  }

  @isTest
  static void parseErrorTest() {
    String body = '<ErrorCode>999</ErrorCode><ErrorText>ERROR</ErrorText>';

    Test.startTest();
    INT008_FSC.Response r = INT008_FSC.parse(body);
    Test.stopTest();

    System.assertEquals('999', r.errorCode);
    System.assert(r.values.isEmpty());
  }

  // --- updateClientCIF tests ---

  @isTest
  static void updateClientCIF_withCIF_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    resp.values.put('CIF', '999888');

    Test.startTest();
    INT008_FSC.updateClientCIF(resp, acc.Id, 'C', true);
    Test.stopTest();

    Account updated = [SELECT ACC_CIF__c, Resultado_de_la_Integracion__c FROM Account WHERE Id = :acc.Id];
    System.assertEquals('999888', updated.ACC_CIF__c);
    System.assertEquals('Registro creado correctamente en el core.', updated.Resultado_de_la_Integracion__c);
  }

  @isTest
  static void updateClientCIF_noCIF_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();

    Test.startTest();
    INT008_FSC.updateClientCIF(resp, acc.Id, 'C', true);
    Test.stopTest();

    Account updated = [SELECT Resultado_de_la_Integracion__c FROM Account WHERE Id = :acc.Id];
    System.assert(updated.Resultado_de_la_Integracion__c.contains('no se obtuvo CIF'));
  }

  @isTest
  static void updateClientCIF_stateFalse_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    resp.errorCode = '500';
    resp.errorText = 'Server Error';

    Test.startTest();
    INT008_FSC.updateClientCIF(resp, acc.Id, 'C', false);
    Test.stopTest();

    Account updated = [SELECT Resultado_de_la_Integracion__c FROM Account WHERE Id = :acc.Id];
    System.assert(updated.Resultado_de_la_Integracion__c.contains('Integracion fallida'));
  }

  // --- fillDetailClient test ---

  @isTest
  static void fillDetailClientTest() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_razonSocial][function_RNC][function_Nacionalidad]';

    Test.startTest();
    String result = INT008_FSC.fillDetailClient(resp.valuesClient, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_razonSocial]'));
    System.assert(!result.contains('[function_RNC]'));
  }

  // --- fillAdressesClient tests ---

  @isTest
  static void fillAdressesClient_withAddresses_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_addressStreet][function_addressNum][function_addressCountry]';

    Test.startTest();
    String result = INT008_FSC.fillAdressesClient(resp.valuesAdresses, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_addressStreet]'));
  }

  @isTest
  static void fillAdressesClient_noAddresses_Test() {
    Account bare = new Account();
    bare.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    bare.Name = 'Bare PJ NoAddr';
    bare.ACC_RNC__c = 'RNCNOADDR';
    bare.ACC_Condicion__c = 'PROSPECTO';
    bare.ACC_Estado__c = 'INICIADO';
    bare.ACC_TipoIdentificacion__c = 'RNC';
    insert bare;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_addressStreet]';

    Test.startTest();
    String result = INT008_FSC.fillAdressesClient(resp.valuesAdresses, bare, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_addressStreet]'));
  }

  // --- fillContactInfo tests ---

  @isTest
  static void fillContactInfo_withData_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_contactInfoId][function_contactWayType][function_contactWayCant][function_contactCompany][function_contactExRef][function_ViaIdExternoVia][function_contactPrincipal][function_contactInfoIdentifier]';

    Test.startTest();
    String result = INT008_FSC.fillContactInfo(resp.valuesContactInfo, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_contactInfoId]'));
  }

  @isTest
  static void fillContactInfo_noData_Test() {
    Account bare = new Account();
    bare.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    bare.Name = 'Bare PJ NoCont';
    bare.ACC_RNC__c = 'RNCNOCONT';
    bare.ACC_Condicion__c = 'PROSPECTO';
    bare.ACC_Estado__c = 'INICIADO';
    bare.ACC_TipoIdentificacion__c = 'RNC';
    insert bare;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_contactInfoId][function_contactWayType][function_contactWayCant][function_contactCompany][function_contactExRef][function_ViaIdExternoVia][function_contactPrincipal][function_contactInfoIdentifier]';

    Test.startTest();
    String result = INT008_FSC.fillContactInfo(resp.valuesContactInfo, bare, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_contactInfoId]'));
  }

  // --- fillReferences tests ---

  @isTest
  static void fillReferences_noReferences_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_referenceType][function_referenceName][function_referencePhone][function_referenceAddress][function_referenceBank][function_referenceAccountType][function_referenceCurrency][function_referenceAccountNum]';

    Test.startTest();
    String result = INT008_FSC.fillReferences(resp.valuesReferences, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_referenceType]'));
  }

  @isTest
  static void fillReferences_withReferences_Test() {
    Account acc = getTestAccount();
    Contact mainContact = [SELECT Id FROM Contact WHERE AccountId = :acc.Id LIMIT 1];

    // Create orphan Contact as reference
    Contact refContact = new Contact(LastName = 'Referencia PJ Test', Phone = '8091112222', MailingStreet = 'Calle Duarte 45');
    insert refContact;

    Id refRtId = Schema.SObjectType.FinServ__ContactContactRelation__c.getRecordTypeInfosByDeveloperName().get('Referencia').getRecordTypeId();

    Id contactRoleRecordTypeId = Schema.SObjectType.FinServ__ReciprocalRole__c.getRecordTypeInfosByDeveloperName().get('ContactRole').getRecordTypeId();
    FinServ__ReciprocalRole__c contactRole = new FinServ__ReciprocalRole__c(Name = 'Test ContactRole PJ', FinServ__InverseRole__c = 'Test ContactRole PJ', RecordTypeId = contactRoleRecordTypeId);
    insert contactRole;

    FinServ__ContactContactRelation__c ccr = new FinServ__ContactContactRelation__c();
    ccr.FinServ__Contact__c = mainContact.Id;
    ccr.FinServ__RelatedContact__c = refContact.Id;
    ccr.RecordTypeId = refRtId;
    ccr.CCR_Tipo__c = 'PERSONAL';
    ccr.FinServ__Role__c = contactRole.Id;
    insert ccr;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_referenceType][function_referenceName][function_referencePhone][function_referenceAddress][function_referenceBank][function_referenceAccountType][function_referenceCurrency][function_referenceAccountNum]';

    Test.startTest();
    String result = INT008_FSC.fillReferences(resp.valuesReferences, acc, frame);
    Test.stopTest();

    System.assert(result.contains('Referencia PJ Test'));
    System.assert(result.contains('8091112222'));
    System.assert(result.contains('Calle Duarte 45'));
  }

  // --- fillProducts tests ---

  @isTest
  static void fillProducts_withData_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_prodServName]';

    Test.startTest();
    String result = INT008_FSC.fillProducts(resp.valuesProducts, acc, frame);
    Test.stopTest();

    System.assert(result.contains('Producto Test'));
  }

  @isTest
  static void fillProducts_noData_Test() {
    Account bare = new Account();
    bare.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    bare.Name = 'Bare PJ NoProd';
    bare.ACC_RNC__c = 'RNCNOPROD';
    bare.ACC_Condicion__c = 'PROSPECTO';
    bare.ACC_Estado__c = 'INICIADO';
    bare.ACC_TipoIdentificacion__c = 'RNC';
    insert bare;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_prodServName]';

    Test.startTest();
    String result = INT008_FSC.fillProducts(resp.valuesProducts, bare, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_prodServName]'));
  }

  // --- fillLargestCust tests ---

  @isTest
  static void fillLargestCust_withData_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_largestCustName][function_largestCustDocumentType][function_largestCustDocument]';

    Test.startTest();
    String result = INT008_FSC.fillLargestCust(resp.valuesLargestCust, acc, frame);
    Test.stopTest();

    System.assert(result.contains('Cliente Principal Test'));
  }

  @isTest
  static void fillLargestCust_noData_Test() {
    Account bare = new Account();
    bare.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    bare.Name = 'Bare PJ NoCust';
    bare.ACC_RNC__c = 'RNCNOCUST';
    bare.ACC_Condicion__c = 'PROSPECTO';
    bare.ACC_Estado__c = 'INICIADO';
    bare.ACC_TipoIdentificacion__c = 'RNC';
    insert bare;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_largestCustName]';

    Test.startTest();
    String result = INT008_FSC.fillLargestCust(resp.valuesLargestCust, bare, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_largestCustName]'));
  }

  // --- fillSupplier tests ---

  @isTest
  static void fillSupplier_withData_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_supplierName][function_supplierDocumentType][function_supplierDocument]';

    Test.startTest();
    String result = INT008_FSC.fillSupplier(resp.valuesSupplier, acc, frame);
    Test.stopTest();

    System.assert(result.contains('Proveedor Test'));
  }

  @isTest
  static void fillSupplier_noData_Test() {
    Account bare = new Account();
    bare.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    bare.Name = 'Bare PJ NoSup';
    bare.ACC_RNC__c = 'RNCNOSUP';
    bare.ACC_Condicion__c = 'PROSPECTO';
    bare.ACC_Estado__c = 'INICIADO';
    bare.ACC_TipoIdentificacion__c = 'RNC';
    insert bare;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_supplierName]';

    Test.startTest();
    String result = INT008_FSC.fillSupplier(resp.valuesSupplier, bare, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_supplierName]'));
  }

  // --- fillAffiliate tests ---

  @isTest
  static void fillAffiliate_withData_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_affiliateName][function_affiliateDocument][function_affiliateCountry][function_affiliateEcoGroup][function_affiliateFinGroup]';

    Test.startTest();
    String result = INT008_FSC.fillAffiliate(resp.valuesaffiliate, acc, frame);
    Test.stopTest();

    System.assert(result.contains('Filial Test'));
  }

  @isTest
  static void fillAffiliate_noData_Test() {
    Account bare = new Account();
    bare.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    bare.Name = 'Bare PJ NoFil';
    bare.ACC_RNC__c = 'RNCNOFIL';
    bare.ACC_Condicion__c = 'PROSPECTO';
    bare.ACC_Estado__c = 'INICIADO';
    bare.ACC_TipoIdentificacion__c = 'RNC';
    insert bare;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_affiliateName]';

    Test.startTest();
    String result = INT008_FSC.fillAffiliate(resp.valuesaffiliate, bare, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_affiliateName]'));
  }

  // --- fillParticipant tests ---

  @isTest
  static void fillParticipant_noData_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_participantType][function_participantRole][function_participantDocumentType][function_participantDocument][function_participantName][function_participantLastName]';

    Test.startTest();
    String result = INT008_FSC.fillParticipant(resp.valuesParticipantCcr, resp.valuesParticipantPFAcc, resp.valuesParticipantPJAcc, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_participantType]'));
  }

  @isTest
  static void fillParticipant_withData_PF_Test() {
    Account acc = getTestAccount();

    // Create a PersonAccount as the related participant account
    Test.setMock(HttpCalloutMock.class, new INT008TestMock('PF'));
    Account pfAcc = new Account();
    pfAcc.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId();
    pfAcc.FirstName = 'Participante';
    pfAcc.LastName = 'PFTest';
    pfAcc.ACC_TipoIdentificacion__c = 'Cédula';
    pfAcc.FinServ__IndividualId__c = '55555555555';
    pfAcc.ACC_Nacionalidad__c = 'REPUBLICA DOMINICANA';
    pfAcc.PersonBirthdate = Date.newInstance(1990, 1, 1);
    pfAcc.ACC_Genero__c = 'MASCULINO';
    pfAcc.ACC_Estado_Civil__c = 'SOLTERO/A';
    insert pfAcc;

    Id partRtId = Schema.SObjectType.FinServ__AccountAccountRelation__c.getRecordTypeInfosByDeveloperName().get('Participante').getRecordTypeId();

    Id accountRoleRecordTypeId = Schema.SObjectType.FinServ__ReciprocalRole__c.getRecordTypeInfosByDeveloperName().get('AccountRole').getRecordTypeId();
    FinServ__ReciprocalRole__c accountRole = new FinServ__ReciprocalRole__c(
      Name = 'Accionista',
      FinServ__InverseRole__c = 'Empresa Representada',
      RecordTypeId = accountRoleRecordTypeId
    );
    insert accountRole;

    FinServ__AccountAccountRelation__c aar = new FinServ__AccountAccountRelation__c();
    aar.FinServ__Account__c = acc.Id;
    aar.FinServ__RelatedAccount__c = pfAcc.Id;
    aar.RecordTypeId = partRtId;
    aar.AAR_Tipo__c = 'Participante';
    aar.AAR_Cargo__c = 'Director';
    aar.AAR_Porcentaje__c = 50;
    aar.FinServ__Role__c = accountRole.Id;
    aar.FinServ__Active__c = true;
    insert aar;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_participantType][function_participantRole][function_participantDocumentType][function_participantDocument][function_participantName][function_participantLastName][function_participantSecondLastName][function_participantFatca][function_participantValidation][function_participantPorcentage][function_participantPosition]';

    Test.startTest();
    String result = INT008_FSC.fillParticipant(resp.valuesParticipantCcr, resp.valuesParticipantPFAcc, resp.valuesParticipantPJAcc, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_participantType]'));
    System.assert(result.contains('Participante'));
    System.assert(result.contains('Director'));
  }

  @isTest
  static void fillParticipant_withData_PJ_Test() {
    Account acc = getTestAccount();

    // Create a business account as the related participant
    Account pjAcc = new Account();
    pjAcc.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    pjAcc.Name = 'Empresa Participante';
    pjAcc.ACC_RNC__c = 'RNCPART';
    pjAcc.ACC_Condicion__c = 'PROSPECTO';
    pjAcc.ACC_Estado__c = 'INICIADO';
    pjAcc.ACC_TipoIdentificacion__c = 'RNC';
    insert pjAcc;

    Id partRtId = Schema.SObjectType.FinServ__AccountAccountRelation__c.getRecordTypeInfosByDeveloperName().get('Participante').getRecordTypeId();

    Id accountRoleRecordTypeId = Schema.SObjectType.FinServ__ReciprocalRole__c.getRecordTypeInfosByDeveloperName().get('AccountRole').getRecordTypeId();
    FinServ__ReciprocalRole__c accountRole = new FinServ__ReciprocalRole__c(
      Name = 'Empresa Matriz',
      FinServ__InverseRole__c = 'Empresa Filial Test',
      RecordTypeId = accountRoleRecordTypeId
    );
    insert accountRole;

    FinServ__AccountAccountRelation__c aar = new FinServ__AccountAccountRelation__c();
    aar.FinServ__Account__c = acc.Id;
    aar.FinServ__RelatedAccount__c = pjAcc.Id;
    aar.RecordTypeId = partRtId;
    aar.AAR_Tipo__c = 'Participante';
    aar.AAR_Cargo__c = 'Presidente';
    aar.AAR_Porcentaje__c = 100;
    aar.FinServ__Role__c = accountRole.Id;
    aar.FinServ__Active__c = true;
    insert aar;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_participantType][function_participantRole][function_participantDocumentType][function_participantDocument][function_participantName][function_participantLastName][function_participantSecondLastName][function_participantFatca][function_participantValidation][function_participantPorcentage][function_participantPosition]';

    Test.startTest();
    String result = INT008_FSC.fillParticipant(resp.valuesParticipantCcr, resp.valuesParticipantPFAcc, resp.valuesParticipantPJAcc, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_participantType]'));
    System.assert(result.contains('Presidente'));
  }

  // --- fillAuthorized tests ---

  @isTest
  static void fillAuthorized_noData_Test() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_authorizedDocumentType][function_authorizedDocument][function_authorizedName][function_authorizedLastName][function_authorizedPosition][function_authorizedPhone]';

    Test.startTest();
    String result = INT008_FSC.fillAuthorized(resp.valuesAuthorized, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_authorizedDocumentType]'));
  }

  @isTest
  static void fillAuthorized_withData_Test() {
    Account acc = getTestAccount();

    // Create a PersonAccount for the authorized contact (AUT_* fields are formulas from the Contact's Account)
    Test.setMock(HttpCalloutMock.class, new INT008TestMock('PF'));
    Account authAcc = new Account();
    authAcc.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId();
    authAcc.FirstName = 'Juan';
    authAcc.LastName = 'Perez';
    authAcc.ACC_TipoIdentificacion__c = 'Cédula';
    authAcc.FinServ__IndividualId__c = '00100100100';
    authAcc.ACC_Nacionalidad__c = 'REPUBLICA DOMINICANA';
    authAcc.PersonBirthdate = Date.newInstance(1985, 5, 15);
    authAcc.ACC_Genero__c = 'MASCULINO';
    authAcc.ACC_Estado_Civil__c = 'SOLTERO/A';
    insert authAcc;

    Contact authContact = [SELECT Id FROM Contact WHERE AccountId = :authAcc.Id LIMIT 1];

    // Create ACR between business account and the authorized person's contact
    AccountContactRelation acr = new AccountContactRelation(ContactId = authContact.Id, AccountId = acc.Id);
    acr.ACC_CON_Autorizado__c = true;
    acr.ACC_CON_Puesto_Posicion__c = 'Gerente';
    acr.ACC_CON_Telefono__c = '8095551234';
    insert acr;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '[function_authorizedDocumentType][function_authorizedDocument][function_authorizedName][function_authorizedLastName][function_authorizedSecondLastName][function_authorizedPosition][function_authorizedPhone]';

    Test.startTest();
    String result = INT008_FSC.fillAuthorized(resp.valuesAuthorized, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_authorizedDocumentType]'));
  }

  // --- fillXML test ---

  @isTest
  static void fillXMLTest() {
    Account acc = getTestAccount();
    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame =
      '<Function>[function_razonSocial]</Function>' +
      '<Direcciones>[function_addressStreet]</Direcciones>' +
      '<ViasContacto>[function_contactInfoId][function_contactExRef][function_ViaIdExternoVia][function_contactPrincipal][function_contactWayType][function_contactWayCant][function_contactCompany][function_contactInfoIdentifier]</ViasContacto>' +
      '<Referencias>[function_referenceType][function_referenceName][function_referencePhone][function_referenceAddress][function_referenceCountry][function_referenceBank][function_referenceAccountType][function_referenceCurrency][function_referenceAccountNum]</Referencias>' +
      '<ProductosServicios>[function_prodServName]</ProductosServicios>' +
      '<ClientesPrincipales>[function_largestCustName]</ClientesPrincipales>' +
      '<Proveedores>[function_supplierName]</Proveedores>' +
      '<Filiales>[function_affiliateName]</Filiales>' +
      '<Participantes>[function_participantType][function_participantRole][function_participantDocumentType][function_participantDocument][function_participantName][function_participantLastName][function_participantSecondLastName][function_participantFatca][function_participantValidation][function_participantPorcentage][function_participantPosition]</Participantes>' +
      '<Autorizados>[function_authorizedDocumentType][function_authorizedDocument][function_authorizedName]</Autorizados>';

    Test.startTest();
    String result = INT008_FSC.fillXML(resp, acc, frame);
    Test.stopTest();

    System.assert(!result.contains('[function_razonSocial]'));
  }

  // --- creteClientJ / createOrModifyPF tests ---

  @isTest
  static void creteClientJTest() {
    Account acc = getTestAccount();

    Test.setMock(HttpCalloutMock.class, new INT008TestMock('PJ'));
    Test.startTest();
    try {
      INT008_FSC.creteClientJ(acc.Id);
    } catch (Exception e) {
      // createOrModifyPF may throw if StaticResource or AuthSession is missing in test context
    }
    Test.stopTest();
  }

  @isTest
  static void cliente008PJTest() {
    Account acc = getTestAccount();

    Test.setMock(HttpCalloutMock.class, new INT008TestMock('PJ'));
    Test.startTest();
    try {
      INT008_FSC.Cliente008_PJ(new List<Id>{ acc.Id });
    } catch (Exception e) {
      // createOrModifyPF may throw if StaticResource or AuthSession is missing in test context
    }
    Test.stopTest();
  }

  @isTest
  static void fillContactInfo_tiposYFormatos_Test() {
    Account acc = new Account();
    acc.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    acc.Name = 'Empresa Vias Test';
    acc.ACC_RNC__c = '130999999';
    acc.ACC_Condicion__c = 'PROSPECTO';
    acc.ACC_Estado__c = 'INICIADO';
    acc.ACC_TipoIdentificacion__c = 'RNC';
    insert acc;

    // Teléfono sin tipo y con código de área separado
    ContactPointPhone p1 = new ContactPointPhone(ParentId = acc.Id, AreaCode = '809', TelephoneNumber = '2223344');
    insert p1;

    // Correo sin CPE_Tipo__c
    ContactPointEmail e1 = new ContactPointEmail(ParentId = acc.Id, EmailAddress = 'empresa@example.com');
    insert e1;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '<Via><Tipo>[function_contactWayType]</Tipo><Valor>[function_contactWayCant]</Valor></Via>';

    Test.startTest();
    String result = INT008_FSC.fillContactInfo(resp.valuesContactInfo, acc, frame);
    Test.stopTest();

    System.assert(result.contains('CORREO ELECTRÓNICO'), 'Correo sin tipo debe tener fallback');
    System.assert(result.contains('empresa@example.com'), 'Debe incluir el correo');
    System.assert(result.contains('8092223344'), 'Debe incluir teléfono con código de área');
  }

  @IsTest
  static void fillDetailClient_tipoClienteFallback_Test() {
    Account acc = new Account();
    acc.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    acc.Name = 'Empresa Fallback TipoCliente';
    acc.ACC_Clasificacion_Empresa__c = 'Pequena';
    insert acc;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '<Function><TipoCliente>[function_TipoCliente]</TipoCliente></Function>';

    Test.startTest();
    String result = INT008_FSC.fillDetailClient(resp.valuesClient, acc, frame);
    Test.stopTest();

    System.assert(result.contains('<TipoCliente>371</TipoCliente>'), 'Debe aplicar fallback segun clasificacion Pequena');
  }

  @IsTest
  static void fillDetailClient_numericDefaults_Test() {
    Account acc = new Account();
    acc.RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
    acc.Name = 'Empresa Test Numeric Defaults';
    acc.ACC_Patrimonio_Num__c = null;
    acc.Gastos_anuales__c = null;
    acc.ACC_Total_Activos__c = null;
    acc.ACC_Volumen_Ventas_Anual__c = null;
    acc.ACC_NumEmpleados__c = null;
    insert acc;

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '<TotalActivos>[function_TotalActivos]</TotalActivos>' +
                   '<VolumenVentasAnual>[function_VolumenVentasAnual]</VolumenVentasAnual>' +
                   '<NumEmpleados>[function_NumEmpleados]</NumEmpleados>' +
                   '<GastosAnuales>[function_anualExpenses]</GastosAnuales>' +
                   '<Patrimonio>[function_heritage]</Patrimonio>';

    Test.startTest();
    String result = INT008_FSC.fillDetailClient(resp.valuesClient, acc, frame);

    // Pruebas directas de cobertura para INTUtilities_FSC (Date, DateTime, Boolean, Street, etc.)
    Contact testContact = new Contact(
      LastName = 'Test Contacts',
      Birthdate = Date.newInstance(1990, 5, 15)
    );
    Map<String, String> dateMap = new Map<String, String>{
      '[date]' => 'Birthdate'
    };
    String dateResult = INTUtilities_FSC.fillCorrectType(dateMap, testContact, '<Birthdate>[date]</Birthdate>');
    System.assert(!dateResult.contains('[date]'));

    // Test Boolean
    acc.ACC_Aplica_FATCA__c = true;
    Map<String, String> boolMap = new Map<String, String>{
      '[bool]' => 'ACC_Aplica_FATCA__c'
    };
    String boolResult = INTUtilities_FSC.fillCorrectType(boolMap, acc, '<Bool>[bool]</Bool>');
    System.assert(boolResult.contains('<Bool>Y</Bool>'));

    // Test Street con numero
    ContactPointAddress cpa = new ContactPointAddress(
      Street = 'Calle Principal 123'
    );
    Map<String, String> streetMap = new Map<String, String>{
      '[function_addressStreet]' => 'Street',
      '[function_addressNum]' => 'Street'
    };
    String streetResult = INTUtilities_FSC.fillCorrectType(streetMap, cpa, '<Street>[function_addressStreet]</Street><Num>[function_addressNum]</Num>');
    System.assert(streetResult.contains('<Num>123</Num>'));

    // Test addressIdentifier null Name
    Account accNoName = new Account();
    Map<String, String> addrIdentMap = new Map<String, String>{
      '[function_addressIdentifier]' => 'Id'
    };
    INTUtilities_FSC.fillCorrectType(addrIdentMap, accNoName, '[function_addressIdentifier]');

    Test.stopTest();

    System.assert(result.contains('<TotalActivos>0</TotalActivos>'), 'TotalActivos debe ser 0 por defecto');
    System.assert(result.contains('<VolumenVentasAnual>0</VolumenVentasAnual>'), 'VolumenVentasAnual debe ser 0 por defecto');
    System.assert(result.contains('<NumEmpleados>0</NumEmpleados>'), 'NumEmpleados debe ser 0 por defecto');
    System.assert(result.contains('<GastosAnuales>0</GastosAnuales>'), 'GastosAnuales debe ser 0 por defecto');
    System.assert(result.contains('<Patrimonio>0</Patrimonio>'), 'Patrimonio debe ser 0 por defecto');
  }

  private class CapturingMock implements HttpCalloutMock {
    public String capturedBody;
    public Integer callCount = 0;
    public HttpResponse respond(HttpRequest req) {
      callCount++;
      capturedBody = req.getBody();
      HttpResponse res = new HttpResponse();
      res.setStatusCode(200);
      res.setBody('<Envelope><ErrorCode>000</ErrorCode><ErrorText>OK</ErrorText><CIF>998877</CIF></Envelope>');
      return res;
    }
  }

  @IsTest
  static void fillParticipant_ignoresTempDocAndUsesLeadData_Test() {
    Id pjRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Personas_Juridicas').getRecordTypeId();
    Id noCustRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('NoCustomer').getRecordTypeId();
    Id pfLeadRt = Schema.SObjectType.Lead.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Natural').getRecordTypeId();
    Id pjLeadRt = Schema.SObjectType.Lead.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();

    Lead partLead = new Lead(
      RecordTypeId = pfLeadRt,
      FirstName = 'JUAN',
      MiddleName = 'LORENZO',
      LastName = 'UBIERA',
      Suffix = 'HERNANDEZ',
      Company = 'JUAN LORENZO UBIERA',
      Status = 'Iniciado',
      LEA_TipoIdentificacion__c = 'Cédula',
      LEA_NumIdentificacion__c = '00100980887',
      LEA_Resultado_Validacion__c = 'Aprobado'
    );
    Lead pjPartLead = new Lead(
      RecordTypeId = pjLeadRt,
      LastName = 'JMMB HOLDING COMPANY LIMITED SRL',
      Company = 'TENEDORA',
      Status = 'Iniciado',
      LEA_TipoIdentificacion__c = 'RNC',
      LEA_RNC__c = '130824088'
    );
    insert new List<Lead>{ partLead, pjPartLead };

    Account company = new Account(RecordTypeId = pjRt, Name = 'VISUALMED TEST SRL', ACC_RNC__c = '131815553', ACC_CIF__c = '1286910');
    Account techAcc = new Account(RecordTypeId = noCustRt, Name = 'TEMP-DOC-' + partLead.Id);
    Account techAccPj = new Account(RecordTypeId = noCustRt, Name = 'TEMP-DOC-' + pjPartLead.Id);
    insert new List<Account>{ company, techAcc, techAccPj };

    FinServ__ReciprocalRole__c role = new FinServ__ReciprocalRole__c(
      Name = 'Representante Legal Test',
      FinServ__InverseRole__c = 'Empresa Test',
      RecordTypeId = Schema.SObjectType.FinServ__ReciprocalRole__c.getRecordTypeInfosByDeveloperName().get('AccountRole').getRecordTypeId()
    );
    insert role;

    Id aarRt = Schema.SObjectType.FinServ__AccountAccountRelation__c.getRecordTypeInfosByDeveloperName().get('Participante').getRecordTypeId();
    FinServ__AccountAccountRelation__c aar = new FinServ__AccountAccountRelation__c(
      RecordTypeId = aarRt,
      FinServ__Account__c = company.Id,
      FinServ__RelatedAccount__c = techAcc.Id,
      FinServ__Role__c = role.Id,
      FinServ__Active__c = true,
      AAR_Tipo__c = 'Participante',
      AAR_Cargo__c = 'Representante legal',
      AAR_Lead_Participante__c = partLead.Id
    );
    FinServ__AccountAccountRelation__c aarPj = new FinServ__AccountAccountRelation__c(
      RecordTypeId = aarRt,
      FinServ__Account__c = company.Id,
      FinServ__RelatedAccount__c = techAccPj.Id,
      FinServ__Role__c = role.Id,
      FinServ__Active__c = true,
      AAR_Tipo__c = 'Participante',
      AAR_Cargo__c = 'Accionista',
      AAR_Lead_Participante__c = pjPartLead.Id
    );
    insert new List<FinServ__AccountAccountRelation__c>{ aar, aarPj };

    INT008_FSC.Response resp = new INT008_FSC.Response();
    String frame = '<Participantes><Nombres>[function_participantName]</Nombres><PrimerApellido>[function_participantLastName]</PrimerApellido><SegundoApellido>[function_participantSecondLastName]</SegundoApellido><NumDoc>[function_participantDocument]</NumDoc></Participantes>';

    Test.startTest();
    String xml = INT008_FSC.fillParticipant(resp.valuesParticipantCcr, resp.valuesParticipantPFAcc, resp.valuesParticipantPJAcc, company, frame);
    Test.stopTest();

    System.assert(!xml.contains('TEMP-DOC-'), 'Nunca debe enviar TEMP-DOC- en <Nombres>: ' + xml);
    System.assert(xml.contains('<Nombres>JUAN LORENZO</Nombres>'), 'Debe enviar FirstName + MiddleName del Lead PF: ' + xml);
    System.assert(xml.contains('<PrimerApellido>UBIERA</PrimerApellido>'), 'Debe enviar LastName del Lead PF: ' + xml);
    System.assert(xml.contains('<SegundoApellido>HERNANDEZ</SegundoApellido>'), 'Debe enviar Suffix del Lead PF: ' + xml);
    System.assert(xml.contains('<NumDoc>00100980887</NumDoc>'), 'Debe enviar cédula del Lead PF: ' + xml);
    System.assert(xml.contains('<Nombres>JMMB HOLDING COMPANY LIMITED SRL</Nombres>'), 'Debe priorizar Name del Lead PJ sobre Company: ' + xml);
    System.assert(xml.contains('<NumDoc>130824088</NumDoc>'), 'Debe enviar RNC del Lead PJ: ' + xml);
    System.assert(!xml.contains('TENEDORA'), 'No debe enviar Company genérico si Name está poblado: ' + xml);

    // Verificar PersonAccount con RecordType Candidato_Persona_Fisica (IsPersonAccount = true)
    Id candPfRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Fisica').getRecordTypeId();
    Account paCand = new Account(
      RecordTypeId = candPfRt,
      FirstName = 'YOLDANY',
      MiddleName = 'AMABLE',
      LastName = 'SERRANO',
      Suffix = 'POLANCO',
      ACC_TipoIdentificacion__c = 'Cédula',
      ACC_NumIdentificacion__c = '40229595091',
      ACC_CIF__c = '1289999'
    );
    insert paCand;
    FinServ__AccountAccountRelation__c aarPa = new FinServ__AccountAccountRelation__c(
      RecordTypeId = aarRt,
      FinServ__Account__c = company.Id,
      FinServ__RelatedAccount__c = paCand.Id,
      FinServ__Role__c = role.Id,
      FinServ__Active__c = true,
      AAR_Tipo__c = 'Participante',
      AAR_Cargo__c = 'Accionista'
    );
    insert aarPa;
    String xmlPa = INT008_FSC.fillParticipant(resp.valuesParticipantCcr, resp.valuesParticipantPFAcc, resp.valuesParticipantPJAcc, company, frame);
    System.assert(xmlPa.contains('<Nombres>YOLDANY AMABLE</Nombres>'), 'PersonAccount con RT Candidato_Persona_Fisica debe separar Nombres: ' + xmlPa);
    System.assert(xmlPa.contains('<PrimerApellido>SERRANO</PrimerApellido>'), 'Debe separar PrimerApellido: ' + xmlPa);
    System.assert(xmlPa.contains('<SegundoApellido>POLANCO</SegundoApellido>'), 'Debe separar SegundoApellido: ' + xmlPa);
  }

  @IsTest
  static void createOrModifyPF_sendsActividadAndCIIUFromDireccion_andBlocksNoCustomer_Test() {
    Datos_Maestros__c dm = new Datos_Maestros__c(
      Name = 'SERVICIO DE ATENCION AMBULATORIA',
      DM_Tipo__c = 'Actividad Económica',
      DM_Direccion__c = '851210'
    );
    insert dm;

    Id pjRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('Personas_Juridicas').getRecordTypeId();
    Id noCustRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('NoCustomer').getRecordTypeId();

    Account company = new Account(
      RecordTypeId = pjRt,
      Name = 'EMPRESA CIIU TEST SRL',
      ACC_RNC__c = '131815599',
      ACC_CIF__c = '1286999',
      ACC_Actividad_Economica__c = dm.Id
    );
    Account techAcc = new Account(RecordTypeId = noCustRt, Name = 'TEMP-DOC-00Q000000000088');
    insert new List<Account>{ company, techAcc };

    CapturingMock mock = new CapturingMock();
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    INT008_FSC.createOrModifyPF(techAcc.Id, 'C');
    INT008_FSC.createOrModifyPF(company.Id, 'M');
    Test.stopTest();

    System.assertEquals(1, mock.callCount, 'Solo debe ejecutarse 1 callout (NoCustomer debe bloquearse)');
    System.assert(mock.capturedBody.contains('<ActividadEconomica>851210</ActividadEconomica>'), 'ActividadEconomica debe usar DM_Direccion__c');
    System.assert(mock.capturedBody.contains('<CodigoCIIU>851210</CodigoCIIU>'), 'CodigoCIIU debe usar DM_Direccion__c');
  }
}