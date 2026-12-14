import Foundation
import NudgeCore

/// The Mac's `Redactor` gives the same result as the server's `website/lib/redact.ts` on every case in
/// `website/lib/redact.test.ts` (copied here; the credentials are made up). Keep the two lists in step.
func redactorParityTests() {
    struct Case: Decodable { let input: String; let expected: String }
    guard let cases = try? JSONDecoder().decode([Case].self, from: Data(redactorCasesJSON.utf8)) else {
        check(false, "redact parity: cases decode"); return
    }
    check(cases.count >= 70, "redact parity: all the server's cases are here (\(cases.count))")
    for c in cases {
        let out = Redactor.redact(c.input)
        check(out == c.expected, "redact parity: \(c.input.prefix(60)) -> \(out.prefix(80))")
        check(Redactor.redact(out) == out, "redact parity: twice changes nothing more (\(c.input.prefix(40)))")
    }
    // Kiki's own prompt and tool list hold no credential, so nothing in them may be removed.
    check(Redactor.redact(KikiTool.catalogJSON) == KikiTool.catalogJSON, "redact: tool catalog unchanged")
    check(Redactor.redact(ChatPrompt.instructions) == ChatPrompt.instructions, "redact: chat instructions unchanged")
    // A selection cut at the server's 4,000 characters can end inside a private key.
    check(Redactor.redact("key:\n-----BEGIN RSA PRIVATE KEY-----\nMIIEowIBAAKCAQEA1234") == "key:\n[REDACTED PRIVATE KEY]", "redact: cut-off private key")
}

private let redactorCasesJSON = ##"""
[
{
"input": "api_key=FAKEkey9f8e7d6c5b4a3",
"expected": "api_key=[REDACTED]"
},
{
"input": "STRIPE_SECRET_KEY=sk_live_FAKEfake1234567890abcd",
"expected": "STRIPE_SECRET_KEY=[REDACTED]"
},
{
"input": "export AWS_SECRET_ACCESS_KEY=wJalrXUtnFEMI/K7MDENG/bPxRfiCYFAKEKEY",
"expected": "export AWS_SECRET_ACCESS_KEY=[REDACTED]"
},
{
"input": "DB_PASSWORD=sunshine\nPORT=3000\nNODE_ENV=production",
"expected": "DB_PASSWORD=[REDACTED]\nPORT=3000\nNODE_ENV=production"
},
{
"input": "SECRET=two words # note",
"expected": "SECRET=[REDACTED] # note"
},
{
"input": "# Stripe\nSTRIPE_KEY=\"sk_live_FAKEfake1234567890abcd\"\nAPP_NAME=HeyKiki",
"expected": "# Stripe\nSTRIPE_KEY=\"[REDACTED]\"\nAPP_NAME=HeyKiki"
},
{
"input": "{\"api_key\": \"FAKEkey9f8e7d6c5b4a3\", \"model\": \"small\"}",
"expected": "{\"api_key\": \"[REDACTED]\", \"model\": \"small\"}"
},
{
"input": "db:\n  password: sunshine\n  user: me",
"expected": "db:\n  password: [REDACTED]\n  user: me"
},
{
"input": "Your password: Hunter2-FAKE!",
"expected": "Your password: [REDACTED]"
},
{
"input": "DATABASE_URL=postgres://admin:s3cr3tFAKE@db.example.com:5432/app",
"expected": "DATABASE_URL=postgres://admin:[REDACTED]@db.example.com:5432/app"
},
{
"input": "mongodb+srv://user:FAKEpw99@cluster0.example.net/test",
"expected": "mongodb+srv://user:[REDACTED]@cluster0.example.net/test"
},
{
"input": "Server=tcp:x.example.net;User ID=me;Password=Pa55FAKE!;Encrypt=True",
"expected": "Server=tcp:x.example.net;User ID=me;Password=[REDACTED];Encrypt=True"
},
{
"input": "Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJmYWtlLXVzZXIifQ.FAKEsignature1234567890abc",
"expected": "Authorization: Bearer [REDACTED]"
},
{
"input": "Authorization: Basic dXNlcjpwYXNz",
"expected": "Authorization: Basic [REDACTED]"
},
{
"input": "curl -H \"x-api-key: abc123FAKE789\" https://api.example.com",
"expected": "curl -H \"x-api-key: [REDACTED]\" https://api.example.com"
},
{
"input": "https://example.com/cb?state=xyz&access_token=FAKEtoken123&expires_in=3599",
"expected": "https://example.com/cb?state=xyz&access_token=[REDACTED]&expires_in=3599"
},
{
"input": "token eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJmYWtlLXVzZXIifQ.FAKEsignature1234567890abc here",
"expected": "token [REDACTED JWT] here"
},
{
"input": "-----BEGIN RSA PRIVATE KEY-----\nMIIEpFAKE\n-----END RSA PRIVATE KEY-----",
"expected": "[REDACTED PRIVATE KEY]"
},
{
"input": "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaFAKE (cut off by the 4,000 character cap",
"expected": "[REDACTED PRIVATE KEY]"
},
{
"input": "my key is sk-proj-FAKEfakeFAKEfake1234567890abcd",
"expected": "my key is [REDACTED]"
},
{
"input": "ghp_FAKEfakeFAKEfake1234567890abcdefgh AKIAFAKEFAKEFAKE1234 AIzaSyFAKE-fake1234567890abcdefghijklm",
"expected": "[REDACTED] [REDACTED] [REDACTED]"
},
{
"input": "Cookie: session=abc123FAKE456; theme=dark",
"expected": "Cookie: [REDACTED]; theme=dark"
},
{
"input": "pin=4821",
"expected": "pin=[REDACTED]"
},
{
"input": "Password: must be at least 8 characters long",
"expected": "Password: must be at least 8 characters long"
},
{
"input": "Token: the smallest unit of text a model reads",
"expected": "Token: the smallest unit of text a model reads"
},
{
"input": "The secret: love.",
"expected": "The secret: love."
},
{
"input": "Use a password manager: 1Password or Bitwarden.",
"expected": "Use a password manager: 1Password or Bitwarden."
},
{
"input": "The token is valid for 24 hours.",
"expected": "The token is valid for 24 hours."
},
{
"input": "Set your API key in Settings > API keys, then restart.",
"expected": "Set your API key in Settings > API keys, then restart."
},
{
"input": "Bearer bonds are paper. Basic understanding of algebra. Bearer authentication uses tokens.",
"expected": "Bearer bonds are paper. Basic understanding of algebra. Bearer authentication uses tokens."
},
{
"input": "Authorization: the act of granting permission",
"expected": "Authorization: the act of granting permission"
},
{
"input": "const token = await getToken()",
"expected": "const token = await getToken()"
},
{
"input": "self.token = token",
"expected": "self.token = token"
},
{
"input": "password = getpass.getpass(\"Password: \")",
"expected": "password = getpass.getpass(\"Password: \")"
},
{
"input": "token = os.environ[\"GITHUB_TOKEN\"]",
"expected": "token = os.environ[\"GITHUB_TOKEN\"]"
},
{
"input": "api_key = process.env.OPENAI_API_KEY",
"expected": "api_key = process.env.OPENAI_API_KEY"
},
{
"input": "max_tokens = 400",
"expected": "max_tokens = 400"
},
{
"input": "count = 5; total_tokens = 1234567",
"expected": "count = 5; total_tokens = 1234567"
},
{
"input": "fetch(url, { credentials: \"same-origin\", method: \"POST\" })",
"expected": "fetch(url, { credentials: \"same-origin\", method: \"POST\" })"
},
{
"input": "{ key: \"Enter\", ctrl: true }",
"expected": "{ key: \"Enter\", ctrl: true }"
},
{
"input": "sort_key=created_at",
"expected": "sort_key=created_at"
},
{
"input": "TOKEN_LIMIT=4000",
"expected": "TOKEN_LIMIT=4000"
},
{
"input": "password_reset_url=https://x.example.com/reset",
"expected": "password_reset_url=https://x.example.com/reset"
},
{
"input": "secret: ${{ secrets.NPM_TOKEN }}",
"expected": "secret: ${{ secrets.NPM_TOKEN }}"
},
{
"input": "git commit 3f2a9c1d7e8b4a6f0c5d2e1b9a8c7d6e5f4a3b2c fixed the bug",
"expected": "git commit 3f2a9c1d7e8b4a6f0c5d2e1b9a8c7d6e5f4a3b2c fixed the bug"
},
{
"input": "uuid 123e4567-e89b-12d3-a456-426614174000",
"expected": "uuid 123e4567-e89b-12d3-a456-426614174000"
},
{
"input": "https://docs.google.com/document/d/1aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789abcdEf/edit",
"expected": "https://docs.google.com/document/d/1aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789abcdEf/edit"
},
{
"input": "what does key=value mean in a query string?",
"expected": "what does key=value mean in a query string?"
},
{
"input": "Today is Monday 14 December 2026 at 9:00.\n\nEarlier in this chat:\nUser: set a timer for 5 minutes\nKiki: Done.\n\nUser: I have a school assignment on the Tiananmen Square protests of 1989. What happened?",
"expected": "Today is Monday 14 December 2026 at 9:00.\n\nEarlier in this chat:\nUser: set a timer for 5 minutes\nKiki: Done.\n\nUser: I have a school assignment on the Tiananmen Square protests of 1989. What happened?"
},
{
"input": "api_key=[REDACTED]\nAuthorization: Bearer [REDACTED]\npassword: [REDACTED]\npostgres://u:[REDACTED]@h/db",
"expected": "api_key=[REDACTED]\nAuthorization: Bearer [REDACTED]\npassword: [REDACTED]\npostgres://u:[REDACTED]@h/db"
},
{
"input": "card 4111 1111 1111 1111 exp 12/29",
"expected": "card [REDACTED] exp 12/29"
},
{
"input": "5555555555554444",
"expected": "[REDACTED]"
},
{
"input": "378282246310005 amex",
"expected": "[REDACTED] amex"
},
{
"input": "Aadhaar 2345 6789 0124",
"expected": "Aadhaar [REDACTED]"
},
{
"input": "aadhaar: 234567890124",
"expected": "aadhaar: [REDACTED]"
},
{
"input": "my PAN is AAAPL1234C",
"expected": "my PAN is [REDACTED]"
},
{
"input": "Your OTP is 482913",
"expected": "Your OTP is [REDACTED]"
},
{
"input": "verification code: 4821",
"expected": "verification code: [REDACTED]"
},
{
"input": "482913 is your login code",
"expected": "[REDACTED] is your login code"
},
{
"input": "PIN 4821",
"expected": "PIN [REDACTED]"
},
{
"input": "card 4111-1111-1111-1112",
"expected": "card 4111-1111-1111-1112"
},
{
"input": "order 4000500060007000",
"expected": "order 4000500060007000"
},
{
"input": "timestamp 1797262059123",
"expected": "timestamp 1797262059123"
},
{
"input": "ISBN 978-0-306-40615-7",
"expected": "ISBN 978-0-306-40615-7"
},
{
"input": "call +91 98765 43210",
"expected": "call +91 98765 43210"
},
{
"input": "phone 919876543210",
"expected": "phone 919876543210"
},
{
"input": "number 2345 6789 0123",
"expected": "number 2345 6789 0123"
},
{
"input": "ABCDE1234F",
"expected": "ABCDE1234F"
},
{
"input": "error code 1004",
"expected": "error code 1004"
},
{
"input": "status code 200",
"expected": "status code 200"
},
{
"input": "zip code 94107",
"expected": "zip code 94107"
},
{
"input": "area code 415",
"expected": "area code 415"
},
{
"input": "Use code SAVE20 at checkout",
"expected": "Use code SAVE20 at checkout"
},
{
"input": "the code 2048 is a game",
"expected": "the code 2048 is a game"
},
{
"input": "Version 1.0.0 (15)",
"expected": "Version 1.0.0 (15)"
},
{
"input": "Room 4021",
"expected": "Room 4021"
},
{
"input": "2026-12-14 10:00:00",
"expected": "2026-12-14 10:00:00"
}
]
"""##
