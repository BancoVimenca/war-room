public without sharing class FSC_PlanillaDesembolsoSaver {
	private static final String TARGET_SUBSTATUS = 'Creación de crédito';

	public static void save(Id loanAppId, Map<String, Object> inputMap) {
		if (loanAppId == null || loanAppId.getSObjectType() != ResidentialLoanApplication.SObjectType) {
			throw new AuraHandledException('No se recibió una solicitud de crédito válida.');
		}

		ResidentialLoanApplication currentRla = [
			SELECT Id, FSC_UsuarioGestionPlanilla__c
			FROM ResidentialLoanApplication
			WHERE Id = :loanAppId
			LIMIT 1
		];

		if (!isAllowed(currentRla)) {
			throw new AuraHandledException(
				'Usted no tiene autorización para realizar esta acción, solo la persona asignada o el administrador tienen permiso.'
			);
		}

		Map<String, Object> flattenedMap = flattenInputMap(inputMap);
		Map<String, Schema.SObjectField> fields = ResidentialLoanApplication.SObjectType.getDescribe().fields.getMap();
		ResidentialLoanApplication rlaToUpdate = new ResidentialLoanApplication(Id = loanAppId);

		for (String key : flattenedMap.keySet()) {
			if (String.isBlank(key) || key == 'Id' || !fields.containsKey(key)) {
				continue;
			}
			if (!key.startsWith('FSC_') && key != 'Status') {
				continue;
			}

			Schema.DescribeFieldResult fieldDescribe = fields.get(key).getDescribe();
			if (fieldDescribe.isCalculated() || fieldDescribe.isAutoNumber()) {
				continue;
			}

			Object rawObj = flattenedMap.get(key);
			if (isNumericOutOfRange(rawObj, fieldDescribe)) {
				continue;
			}

			rlaToUpdate.put(key, convertValue(rawObj, fieldDescribe));
		}

		rlaToUpdate.FSC_Subestado__c = TARGET_SUBSTATUS;
		FSC_CreditoAprobadoLockService.iniciarPlanillaDesembolso();
		try {
			update rlaToUpdate;
		} finally {
			FSC_CreditoAprobadoLockService.finalizarPlanillaDesembolso();
		}
	}

	private static Map<String, Object> flattenInputMap(Map<String, Object> inputMap) {
		Map<String, Object> flattened = new Map<String, Object>();
		if (inputMap == null) {
			return flattened;
		}

		for (String key : inputMap.keySet()) {
			Object value = inputMap.get(key);
			if (!(value instanceof Map<String, Object>)) {
				flattened.put(key, value);
			}
		}

		flattenNestedMaps(inputMap, flattened);

		if (!hasUsableValue(flattened, 'FSC_TipoGarantia__c') && hasUsableValue(flattened, 'FSC_Tipo_de_Garantia__c')) {
			flattened.put('FSC_TipoGarantia__c', flattened.get('FSC_Tipo_de_Garantia__c'));
		}
		if (!hasUsableValue(flattened, 'FSC_FechaPrimerPagoCapital__c') && hasUsableValue(flattened, 'primerPagoCapital')) {
			flattened.put('FSC_FechaPrimerPagoCapital__c', flattened.get('primerPagoCapital'));
		}

		return flattened;
	}

	private static void flattenNestedMaps(Map<String, Object> sourceMap, Map<String, Object> targetMap) {
		for (String key : sourceMap.keySet()) {
			Object value = sourceMap.get(key);
			if (value instanceof Map<String, Object>) {
				Map<String, Object> childMap = (Map<String, Object>) value;
				for (String childKey : childMap.keySet()) {
					Object childValue = childMap.get(childKey);
					if (!(childValue instanceof Map<String, Object>) && !hasUsableValue(targetMap, childKey)) {
						targetMap.put(childKey, childValue);
					}
				}
				flattenNestedMaps(childMap, targetMap);
			}
		}
	}

	private static Boolean hasUsableValue(Map<String, Object> mapToCheck, String key) {
		if (mapToCheck == null || !mapToCheck.containsKey(key)) {
			return false;
		}
		Object val = mapToCheck.get(key);
		return val != null && !String.isBlank(String.valueOf(val));
	}

	private static Boolean isAllowed(ResidentialLoanApplication rla) {
		return FSC_RoleAuthorizationService.canManageDisbursement(rla.FSC_UsuarioGestionPlanilla__c);
	}

	private static String sanitizeNumericString(String rawValue) {
		String moneda = '(?:RD\\$|US\\$|DOP|USD|EUR|€|\\$)';
		return rawValue
			.trim()
			.replaceFirst('(?i)^([+-]?)\\s*' + moneda + '\\s*', '$1')
			.replaceFirst('(?i)\\s*(?:' + moneda + '|%)\\s*$', '')
			.replace(',', '');
	}

	private static Boolean isNumericOutOfRange(Object value, Schema.DescribeFieldResult fieldDescribe) {
		if (value == null || String.isBlank(String.valueOf(value))) {
			return false;
		}
		Schema.DisplayType fieldType = fieldDescribe.getType();
		if (
			fieldType != Schema.DisplayType.Currency &&
			fieldType != Schema.DisplayType.Double &&
			fieldType != Schema.DisplayType.Percent &&
			fieldType != Schema.DisplayType.Integer
		) {
			return false;
		}
		Integer precision = fieldDescribe.getPrecision();
		Integer scale = fieldDescribe.getScale();
		Integer maxIntegerDigits = precision - (scale != null ? scale : 0);
		if (precision == null || precision <= 0 || maxIntegerDigits <= 0) {
			return false;
		}
		Decimal decVal = value instanceof Decimal
			? (Decimal) value
			: Decimal.valueOf(sanitizeNumericString(String.valueOf(value)));
		return decVal.abs() >= Math.pow(10, maxIntegerDigits);
	}

	private static Object convertValue(Object value, Schema.DescribeFieldResult fieldDescribe) {
		if (value == null || String.isBlank(String.valueOf(value))) {
			return null;
		}

		Schema.DisplayType fieldType = fieldDescribe.getType();
		String rawValue = String.valueOf(value).trim();

		if (fieldType == Schema.DisplayType.Boolean) {
			return value instanceof Boolean ? value : Boolean.valueOf(rawValue);
		}
		if (fieldType == Schema.DisplayType.Currency || fieldType == Schema.DisplayType.Double || fieldType == Schema.DisplayType.Percent) {
			return value instanceof Decimal ? value : Decimal.valueOf(sanitizeNumericString(rawValue));
		}
		if (fieldType == Schema.DisplayType.Integer) {
			return value instanceof Integer ? value : Decimal.valueOf(sanitizeNumericString(rawValue)).intValue();
		}
		if (fieldType == Schema.DisplayType.Date) {
			if (value instanceof Date) {
				return value;
			}
			String datePart = rawValue.contains('T') ? rawValue.substring(0, 10) : (rawValue.length() >= 10 ? rawValue.substring(0, 10) : rawValue);
			if (Pattern.matches('^\\d{2}-\\d{2}-\\d{4}$', datePart)) {
				List<String> parts = datePart.split('-');
				return Date.newInstance(Integer.valueOf(parts[2]), Integer.valueOf(parts[1]), Integer.valueOf(parts[0]));
			}
			return Date.valueOf(datePart);
		}
		if (fieldType == Schema.DisplayType.DateTime) {
			return value instanceof Datetime ? value : Datetime.valueOf(rawValue.replace('T', ' ').replace('Z', ''));
		}

		return rawValue;
	}
}