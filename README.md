# Autotouch AI — Official Haxe SDK

[Autotouch](https://www.autotouch.ai) is the outbound harness that puts account research, buying signals, verified emails and mobile numbers, multichannel sequences, a parallel dialer (up to 6 lines at once), and a unified inbox in one workspace—so both AI agents and reps work from the full context, whether you automate outreach or keep rep approval in the loop.

This repository provides the official Haxe 4.3+ client SDK for the Autotouch Developer REST API (`https://app.autotouch.ai/api`), packaged for [Haxelib](https://lib.haxe.org).

## Features

- Zero external dependencies — built on the Haxe standard library (`haxe.Http` / `sys.Http`, `haxe.Json`)
- Pluggable `transport` callback for deterministic unit testing and custom HTTP runtimes
- Enforces Autotouch REST API rules client-side:
  - `PUT /leads/{id}` accepts scalar profile fields only and directs email/phone additions to `POST /leads/{id}/contact-channels`
  - `POST /leads/delete` and `POST /companies/delete` send the canonical `{"selection":{"mode":"ids","ids":[...]}}` payload
  - `POST /companies/` and `PATCH /companies/{id}` convert numeric `employee_count` values to strings
  - `PATCH /companies/{id}` rejects `domain` mutations

## Installation

Install from Haxelib or directly from GitHub:

```bash
haxelib install autotouch
# Or directly from GitHub:
haxelib git autotouch https://github.com/Autotouch-AI/autotouch-haxe.git
```

## Quick Start

Generate a scoped Developer API Key (`stk_...`) in Autotouch Settings (see the [API Quickstart](https://www.autotouch.ai/docs/api/quickstart)) and set `AUTOTOUCH_API_KEY`:

```haxe
import autotouch.Client;

class Main {
    static function main() {
        // Reads AUTOTOUCH_API_KEY automatically on sys targets, or pass apiKey explicitly
        var client = new Client();

        // Verify credentials and granted scopes (GET /auth/check)
        var auth = client.checkAuth();

        // Create a company (POST /companies/ — numeric employee_count is stringified)
        var company = client.createCompany({
            name: "Acme Corp",
            domain: "acme.com",
            employee_count: 150
        });

        // Create a lead (POST /leads/)
        var lead = client.createLead({
            first_name: "Ada",
            last_name: "Lovelace",
            email: "ada@acme.com",
            company_domain: "acme.com"
        });

        // Update scalar profile fields (PUT /leads/{id})
        client.updateLead(lead.id, {
            job_title: "VP of Sales"
        });

        // Add email or phone contact channels (POST /leads/{id}/contact-channels)
        client.addLeadContactChannels(lead.id, {
            phones: [{number: "+14155550100"}]
        });

        // Query leads (POST /leads/query)
        var page = client.queryLeads({
            search: "acme.com",
            limit: 25
        });

        // Delete leads with canonical selection body (POST /leads/delete)
        client.deleteLeads([lead.id]);
    }
}
```

## API Coverage

| Method | Endpoint | SDK Method |
| --- | --- | --- |
| `GET` | `/auth/check` | `client.checkAuth()` |
| `POST` | `/leads/` | `client.createLead(attrs)` |
| `GET` | `/leads/{id}` | `client.getLead(leadId)` |
| `PUT` | `/leads/{id}` | `client.updateLead(leadId, scalarAttrs)` |
| `POST` | `/leads/{id}/contact-channels` | `client.addLeadContactChannels(leadId, channels)` |
| `POST` | `/leads/query` | `client.queryLeads(?params)` |
| `POST` | `/leads/delete` | `client.deleteLeads(leadIds)` |
| — | Helper (`query` + `update`/`create`) | `client.upsertLeadByEmail(email, ?attrs)` |
| `POST` | `/companies/` | `client.createCompany(attrs)` |
| `GET` | `/companies/{id}` | `client.getCompany(companyId, ?queryParams)` |
| `PATCH` | `/companies/{id}` | `client.updateCompany(companyId, attrs)` |
| `POST` | `/companies/query` | `client.queryCompanies(?params)` |
| `POST` | `/companies/delete` | `client.deleteCompanies(companyIds)` |

## Custom Transport

Pass a `transport` callback in `ClientOptions` for unit testing or custom HTTP backends:

```haxe
var client = new Client({
    apiKey: "stk_test",
    transport: function(req) {
        return {status: 200, body: '{"ok":true}'};
    }
});
```

## Error Handling

All validation, transport, JSON, and non-2xx HTTP errors throw `autotouch.Types.AutotouchException`:

- `e.type`: `"validation_error"`, `"http_error"`, `"transport_error"`, `"encode_error"`, or `"decode_error"`
- `e.status`: HTTP status code (`Null<Int>`)
- `e.message`: Human-readable message extracted from the response body
- `e.body`: Parsed error payload (or raw body)

## Development & Testing

```bash
haxe -cp src -cp test -main TestMain --interp
zip -r autotouch-0.1.0.zip haxelib.json src README.md LICENSE
haxelib newrepo
haxelib install autotouch-0.1.0.zip --always
```

## Documentation & Links

- Website: https://www.autotouch.ai
- API Quickstart: https://www.autotouch.ai/docs/api/quickstart
- CLI Documentation: https://www.autotouch.ai/docs/api/cli

## License

MIT License — see [LICENSE](./LICENSE).
