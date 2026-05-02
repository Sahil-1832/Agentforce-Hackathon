public class ClaimItemHandler {

    public static void handle(List<ClaimItem> newItems, Map<Id, ClaimItem> oldMap) {
        Set<Id> claimIds = new Set<Id>();
        Set<Id> productIds = new Set<Id>();

        for (ClaimItem item : newItems) {
            if (item.ClaimId != null) claimIds.add(item.ClaimId);
            if (item.ProductId != null) productIds.add(item.ProductId);
        }

        // Fetch products
        Map<Id, Product2> productMap = new Map<Id, Product2>(
            [SELECT Id, Price__c FROM Product2 WHERE Id IN :productIds]
        );

        // Determine which claims need EstimatedAmount vs ApprovedAmount update
        Set<Id> claimsForEstimated = new Set<Id>();
        Set<Id> claimsForApproved  = new Set<Id>();

        for (ClaimItem item : newItems) {
            ClaimItem oldItem = (oldMap != null) ? oldMap.get(item.Id) : null;
            Boolean isInsert = (oldMap == null || oldItem == null);
            Boolean statusChangedToApproved = !isInsert
                && item.Status__c == 'Approved'
                && oldItem.Status__c != 'Approved';

            if (isInsert && item.productId != null) {
                claimsForEstimated.add(item.ClaimId);
            }
            if (statusChangedToApproved) {
                claimsForApproved.add(item.ClaimId);
            }
        }

        Map<Id, Claim> claimsToUpdate = new Map<Id, Claim>();

        // --- Scenario 1: Update EstimatedAmount on Insert ---
        if (!claimsForEstimated.isEmpty()) {
            // Fetch all child ClaimItems for these claims with their product prices
            List<ClaimItem> allItemsForClaims = [
                SELECT Id, ClaimId, ProductId, Product.Price__c
                FROM ClaimItem
                WHERE ClaimId IN :claimsForEstimated
            ];

            Map<Id, Decimal> estimatedTotals = new Map<Id, Decimal>();
            for (ClaimItem ci : allItemsForClaims) {
                Decimal price = ci.Product.Price__c ?? 0;
                if (!estimatedTotals.containsKey(ci.ClaimId)) {
                    estimatedTotals.put(ci.ClaimId, 0);
                }
                estimatedTotals.put(ci.ClaimId, estimatedTotals.get(ci.ClaimId) + price);
            }

            for (Id claimId : estimatedTotals.keySet()) {
                if (!claimsToUpdate.containsKey(claimId)) {
                    claimsToUpdate.put(claimId, new Claim(Id = claimId));
                }
                claimsToUpdate.get(claimId).EstimatedAmount = estimatedTotals.get(claimId);
            }
        }

        // --- Scenario 2: Update ApprovedAmount when Status changes to Approved ---
        if (!claimsForApproved.isEmpty()) {
            List<ClaimItem> approvedItems = [
                SELECT Id, ClaimId, product.Price__c
                FROM ClaimItem
                WHERE ClaimId IN :claimsForApproved
                  AND Status__c = 'Approved'
                  AND productId != null
            ];

            Map<Id, Decimal> approvedTotals = new Map<Id, Decimal>();
            for (ClaimItem ci : approvedItems) {
                Decimal price = ci.Product.Price__c ?? 0;
                if (!approvedTotals.containsKey(ci.ClaimId)) {
                    approvedTotals.put(ci.ClaimId, 0);
                }
                approvedTotals.put(ci.ClaimId, approvedTotals.get(ci.ClaimId) + price);
            }

            for (Id claimId : approvedTotals.keySet()) {
                if (!claimsToUpdate.containsKey(claimId)) {
                    claimsToUpdate.put(claimId, new Claim(Id = claimId));
                }
                claimsToUpdate.get(claimId).ApprovedAmount = approvedTotals.get(claimId);
            }
        }

        if (!claimsToUpdate.isEmpty()) {
            update claimsToUpdate.values();
        }
    }
   
    
    //  Static flag prevents recursive trigger execution
    private static Boolean isRunning = false;

    public static void calculateRiskFromItems(List<ClaimItem> newItems) {
        
        // If already running, exit immediately to prevent recursion
        if (isRunning) return;
        isRunning = true;
        
        try {
            Set<Id> claimIds = new Set<Id>();
            for (ClaimItem ci : newItems) {
                if (ci.ClaimId != null && (ci.Status__c == 'Submitted' || ci.Status__c == 'Approved')) {
                    claimIds.add(ci.ClaimId);
                }
            }
            if (claimIds.isEmpty()) return;

            Map<Id, Claim> claimMap = new Map<Id, Claim>(
                [SELECT Id, Asset__c FROM Claim WHERE Id IN :claimIds]
            );

            Set<Id> assetIds = new Set<Id>();
            for (Claim c : claimMap.values()) {
                if (c.Asset__c != null) {
                    assetIds.add(c.Asset__c);
                }
            }

            Map<Id, AssetWarranty> assetWarrantyMap = new Map<Id, AssetWarranty>();
            for (AssetWarranty aw : [
                SELECT Id, AssetId, StartDate, EndDate
                FROM AssetWarranty
                WHERE AssetId IN :assetIds
                ORDER BY StartDate ASC
            ]) {
                if (!assetWarrantyMap.containsKey(aw.AssetId)) {
                    assetWarrantyMap.put(aw.AssetId, aw);
                }
            }

            Set<Id> assetIdSet = new Set<Id>();
            for (Claim c : claimMap.values()) {
                if (c.Asset__c != null) {
                    assetIdSet.add(c.Asset__c);
                }
            }

            Map<Id, Integer> claimItemCountMap = new Map<Id, Integer>();
            for (AggregateResult ar : [
                SELECT Claim.Asset__c aId, COUNT(Id) total
                FROM ClaimItem
                WHERE Claim.Asset__c IN :assetIdSet
                AND Status__c IN ('Submitted', 'Approved')
                GROUP BY Claim.Asset__c
            ]) {
                claimItemCountMap.put((Id) ar.get('aId'), (Integer) ar.get('total'));
            }

            List<ClaimItem> itemsToUpdate = new List<ClaimItem>();

            for (ClaimItem ci : newItems) {
                if (ci.ClaimId == null || !claimMap.containsKey(ci.ClaimId)) continue;

                Claim c = claimMap.get(ci.ClaimId);
                Integer n = claimItemCountMap.containsKey(c.Asset__c)
                    ? claimItemCountMap.get(c.Asset__c)
                    : 0;

                Decimal warrantyYears = 0;

                if (c.Asset__c != null && assetWarrantyMap.containsKey(c.Asset__c)) {
                    AssetWarranty aw = assetWarrantyMap.get(c.Asset__c);
                    if (aw.StartDate != null && aw.EndDate != null) {
                        Integer days = aw.StartDate.daysBetween(aw.EndDate);
                        warrantyYears = days / 365.0;
                    }
                }

                Decimal aiScore;
                if (warrantyYears > 0 && (n / 2.0) <= warrantyYears) {
                    aiScore = ((n / 2.0) / (warrantyYears * 1.25)) * 100;
                } else if (n > warrantyYears) {
                    aiScore = 95;
                } else {
                    aiScore = 0;
                }

                if (aiScore > 100) aiScore = 100;

                // Only add to update list if values actually changed
                if (ci.AI_Score__c != aiScore || ci.Risk_Level__c != (aiScore <= 30 ? 'Low Risk' :
                        aiScore <= 70 ? 'Moderate Risk' :
                        aiScore <= 95 ? 'High Risk' : 'Critical Risk')) {
                    
                    itemsToUpdate.add(new ClaimItem(
                        Id = ci.Id,
                        AI_Score__c = aiScore,
                        Risk_Level__c = aiScore <= 30 ? 'Low Risk' :
                                        aiScore <= 70 ? 'Moderate Risk' :
                                        aiScore <= 95 ? 'High Risk' : 'Critical Risk'
                    ));
                }
            }

            if (!itemsToUpdate.isEmpty()) {
                update itemsToUpdate;
            }

        } finally {
            //  Always reset flag so future legitimate trigger calls work
            isRunning = false;
        }
    }

}