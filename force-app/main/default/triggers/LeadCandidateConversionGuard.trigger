trigger LeadCandidateConversionGuard on Lead (before update) {
    LeadCandidatePolicy.validateConversion(Trigger.new, Trigger.oldMap);
    LeadCandidatePolicy.validateConversionTargetAccount(Trigger.new, Trigger.oldMap);
}