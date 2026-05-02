@RestResource(urlMapping='/twilio/whatsapp')
global with sharing class TwilioWebhookHandler {

    @HttpPost
    global static void handleIncomingMessage() {
        RestRequest req = RestContext.request;
        
        // Twilio sends form-urlencoded → use params
        String fromNumber = req.params.get('From');
        String messageBody = req.params.get('Body');
        String messageSid = req.params.get('MessageSid');

        
        if(fromNumber == null || String.isBlank(fromNumber)){
            fromNumber = '+916238182567';
        }
        System.debug('From: ' + fromNumber);
        System.debug('Message: ' + messageBody);

        // Example: create a Case (your CRM use case)
        Case c = new Case();
        c.Origin = 'WhatsApp';
        c.Subject = 'WhatsApp Message';
        c.Description = messageBody;
        c.SuppliedPhone = fromNumber;
        insert c;
        sendWhatsAppMessageAsync(fromNumber);

        // 🔁 Respond back to Twilio (VERY IMPORTANT)
        RestContext.response.addHeader('Content-Type', 'text/xml');
        RestContext.response.responseBody = Blob.valueOf(
            '<?xml version="1.0" encoding="UTF-8"?>' +
            '<Response>' +
            '<Message>Thank you! Your request has been received.</Message>' +
            '</Response>'
        );
        
        
        
    }
    
    @future(callout=true)
    public static void sendWhatsAppMessageAsync(String toNumber) {
        try {
            String accountSid = System.Label.AccountSID;
            String authToken = System.Label.AuthToken;
    
            String url = 'https://api.twilio.com/2010-04-01/Accounts/' 
                         + accountSid + '/Messages.json';
    
            HttpRequest req = new HttpRequest();
            req.setEndpoint(url);
            req.setMethod('POST');
    
            // Basic Auth
            String auth = accountSid + ':' + authToken;
            String encodedAuth = EncodingUtil.base64Encode(Blob.valueOf(auth));
            req.setHeader('Authorization', 'Basic ' + encodedAuth);
    
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
    
            // IMPORTANT: Twilio format
            String body = 'To=' + 'whatsapp:' + EncodingUtil.urlEncode(toNumber, 'UTF-8') +
                          '&From=' + EncodingUtil.urlEncode('whatsapp:+14155238886', 'UTF-8') + 
                          '&Body=' + EncodingUtil.urlEncode(
                              'Hi thank you for reaching Electr Motors! How may we help you',
                              'UTF-8'
                          );
    		System.debug('body'+body);
            req.setBody(body);
    
            Http http = new Http();
            HttpResponse res = http.send(req);
    
            System.debug('Twilio Response: ' + res.getBody());
    
        } catch (Exception e) {
            System.debug('Error sending WhatsApp message: ' + e.getMessage()+e.getLineNumber());
        }
    }
}