import autotouch.Client;
import autotouch.Types;
import haxe.Json;

typedef RecordedRequest = {
	var method:String;
	var url:String;
	var headers:Map<String, String>;
	var rawBody:Null<String>;
	var body:Dynamic;
}

class TestMain {
	static var passed = 0;
	static var failed = 0;

	static function assertEquals<T>(expected:T, actual:T, label:String):Void {
		if (expected != actual) {
			throw 'Assertion failed [$label]: expected <$expected> but got <$actual>';
		}
	}

	static function assertTrue(cond:Bool, label:String):Void {
		if (!cond) {
			throw 'Assertion failed [$label]: expected true';
		}
	}

	static function assertThrows(fn:Void->Void, expectedType:String, label:String):Void {
		try {
			fn();
		} catch (e:AutotouchException) {
			if (e.type != expectedType) {
				throw 'Assertion failed [$label]: expected error type <$expectedType> but got <${e.type}>';
			}
			return;
		}
		throw 'Assertion failed [$label]: expected AutotouchException($expectedType) to be thrown';
	}

	static function runTest(name:String, fn:Void->Void):Void {
		try {
			fn();
			passed++;
			Sys.println('PASS: $name');
		} catch (e:Dynamic) {
			failed++;
			Sys.println('FAIL: $name -> $e');
		}
	}

	static function makeRecorder(?responder:RecordedRequest->HttpResponse):{
		transport:Transport,
		requests:Array<RecordedRequest>
	} {
		var requests:Array<RecordedRequest> = [];
		var transport:Transport = function(req:HttpRequest):HttpResponse {
			var parsed:Dynamic = req.body != null ? Json.parse(req.body) : null;
			var rec:RecordedRequest = {
				method: req.method,
				url: req.url,
				headers: req.headers,
				rawBody: req.body,
				body: parsed
			};
			requests.push(rec);
			if (responder != null) {
				return responder(rec);
			}
			return {status: 200, body: '{"ok":true}'};
		};
		return {transport: transport, requests: requests};
	}

	public static function main():Void {
		runTest("client validates apiKey and normalizes baseUrl", function() {
			assertThrows(function() {
				new Client({apiKey: "   "});
			}, "validation_error", "blank apiKey");

			var client = new Client({
				apiKey: "  stk_test_123  ",
				baseUrl: "https://app.autotouch.ai/api///"
			});
			assertEquals("stk_test_123", client.apiKey, "trimmed apiKey");
			assertEquals("https://app.autotouch.ai/api", client.baseUrl, "trimmed baseUrl");
		});

		runTest("GET /auth/check sends Bearer token and parses JSON", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"authenticated":true,"scopes":["leads:read"]}'};
			});
			var client = new Client({apiKey: "stk_live_abc", transport: rec.transport});
			var res = client.checkAuth();
			assertEquals(true, res.authenticated, "authenticated");
			assertEquals(1, rec.requests.length, "request count");
			assertEquals("GET", rec.requests[0].method, "method");
			assertEquals("https://app.autotouch.ai/api/auth/check", rec.requests[0].url, "url");
			assertEquals("Bearer stk_live_abc", rec.requests[0].headers.get("Authorization"), "auth header");
			assertEquals("application/json", rec.requests[0].headers.get("Accept"), "accept header");
			assertTrue(!rec.requests[0].headers.exists("Content-Type"), "no content-type on GET");
		});

		runTest("POST /leads/ and GET /leads/{id}", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"id":"lead_1","email":"ada@acme.com"}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			var created = client.createLead({
				first_name: "Ada",
				last_name: "Lovelace",
				email: "ada@acme.com"
			});
			assertEquals("lead_1", created.id, "created id");
			var fetched = client.getLead("lead_1");
			assertEquals("ada@acme.com", fetched.email, "fetched email");
			assertEquals("POST", rec.requests[0].method, "create method");
			assertEquals("https://app.autotouch.ai/api/leads/", rec.requests[0].url, "create url");
			assertEquals("application/json", rec.requests[0].headers.get("Content-Type"), "content-type");
			assertEquals("GET", rec.requests[1].method, "get method");
			assertEquals("https://app.autotouch.ai/api/leads/lead_1", rec.requests[1].url, "get url");
		});

		runTest("PUT /leads/{id} allows scalar fields and rejects contact-channel fields", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"id":"lead_1","job_title":"VP of Sales"}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			var updated = client.updateLead("lead_1", {job_title: "VP of Sales"});
			assertEquals("VP of Sales", updated.job_title, "job_title");
			assertEquals("PUT", rec.requests[0].method, "method");
			assertEquals("https://app.autotouch.ai/api/leads/lead_1", rec.requests[0].url, "url");

			var forbidden = [
				"email",
				"emails",
				"email_addresses",
				"emailAddresses",
				"phone",
				"phones",
				"phone_number",
				"primary_phone",
				"phone_numbers",
				"phoneNumbers"
			];
			for (field in forbidden) {
				var payload:Dynamic = {};
				Reflect.setField(payload, field, "val");
				assertThrows(function() {
					client.updateLead("lead_1", payload);
				}, "validation_error", 'reject $field');
			}
			assertEquals(1, rec.requests.length, "forbidden updates never hit transport");
		});

		runTest("POST /leads/{id}/contact-channels validates channel aliases", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"id":"lead_1","ok":true}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			var res = client.addLeadContactChannels("lead_1", {
				phones: [{number: "+14155550100"}]
			});
			assertEquals(true, res.ok, "ok");
			assertEquals("POST", rec.requests[0].method, "method");
			assertEquals("https://app.autotouch.ai/api/leads/lead_1/contact-channels", rec.requests[0].url, "url");

			assertThrows(function() {
				client.addLeadContactChannels("lead_1", {});
			}, "validation_error", "empty channels");

			assertThrows(function() {
				client.addLeadContactChannels("lead_1", {
					emails: ["a@b.com"],
					email_addresses: ["a@b.com"]
				});
			}, "validation_error", "both email aliases");
		});

		runTest("POST /leads/query wraps limit and cursor into pagination", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"leads":[],"next_cursor":null}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			client.queryLeads({search: "acme.com", limit: 50, cursor: "cur_1"});
			assertEquals("POST", rec.requests[0].method, "method");
			assertEquals("https://app.autotouch.ai/api/leads/query", rec.requests[0].url, "url");
			assertEquals("acme.com", rec.requests[0].body.search, "search");
			assertTrue(!Reflect.hasField(rec.requests[0].body, "limit"), "limit moved to pagination");
			assertEquals(50, rec.requests[0].body.pagination.limit, "pagination.limit");
			assertEquals("cur_1", rec.requests[0].body.pagination.cursor, "pagination.cursor");
		});

		runTest("POST /leads/delete sends canonical selection body", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"deleted":2}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			var res = client.deleteLeads(["lead_1", "lead_2"]);
			assertEquals(2, res.deleted, "deleted");
			assertEquals("POST", rec.requests[0].method, "method");
			assertEquals("https://app.autotouch.ai/api/leads/delete", rec.requests[0].url, "url");
			assertEquals("ids", rec.requests[0].body.selection.mode, "selection.mode");
			assertEquals(2, rec.requests[0].body.selection.ids.length, "selection.ids length");
			assertEquals("lead_1", rec.requests[0].body.selection.ids[0], "id 0");
			assertEquals("lead_2", rec.requests[0].body.selection.ids[1], "id 1");

			assertThrows(function() {
				client.deleteLeads([]);
			}, "validation_error", "empty leadIds");
		});

		runTest("POST /companies/ stringifies numeric employee_count and GET /companies/{id} supports query", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"id":"comp_1","name":"Acme Corp","employee_count":"150"}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			client.createCompany({name: "Acme Corp", domain: "acme.com", employee_count: 150});
			client.getCompany("comp_1", {include_leads: true});
			assertEquals("POST", rec.requests[0].method, "create method");
			assertEquals("https://app.autotouch.ai/api/companies/", rec.requests[0].url, "create url");
			assertEquals("150", rec.requests[0].body.employee_count, "stringified employee_count");
			assertTrue(Std.isOfType(rec.requests[0].body.employee_count, String), "employee_count is String");
			assertEquals("GET", rec.requests[1].method, "get method");
			assertEquals("https://app.autotouch.ai/api/companies/comp_1?include_leads=true", rec.requests[1].url, "get url");
		});

		runTest("PATCH /companies/{id} rejects domain and stringifies employee_count", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"id":"comp_1","employee_count":"250"}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			assertThrows(function() {
				client.updateCompany("comp_1", {domain: "newacme.com"});
			}, "validation_error", "reject domain");

			client.updateCompany("comp_1", {employee_count: 250});
			assertEquals("PATCH", rec.requests[0].method, "method");
			assertEquals("https://app.autotouch.ai/api/companies/comp_1", rec.requests[0].url, "url");
			assertEquals("250", rec.requests[0].body.employee_count, "stringified employee_count");
		});

		runTest("POST /companies/query and POST /companies/delete", function() {
			var rec = makeRecorder(function(_) {
				return {status: 200, body: '{"companies":[],"deleted":1}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			client.queryCompanies({search: "acme"});
			client.deleteCompanies(["comp_1"]);
			assertEquals("POST", rec.requests[0].method, "query method");
			assertEquals("https://app.autotouch.ai/api/companies/query", rec.requests[0].url, "query url");
			assertEquals(false, rec.requests[0].body.qualified_only, "qualified_only default");
			assertEquals(25, rec.requests[0].body.limit, "limit default");
			assertEquals("POST", rec.requests[1].method, "delete method");
			assertEquals("https://app.autotouch.ai/api/companies/delete", rec.requests[1].url, "delete url");
			assertEquals("ids", rec.requests[1].body.selection.mode, "selection.mode");
			assertEquals("comp_1", rec.requests[1].body.selection.ids[0], "selection.ids[0]");
		});

		runTest("HTTP errors throw AutotouchException with status and detail", function() {
			var rec = makeRecorder(function(_) {
				return {status: 401, body: '{"detail":"Invalid API key"}'};
			});
			var client = new Client({apiKey: "stk_bad", transport: rec.transport});
			try {
				client.checkAuth();
				throw "expected exception";
			} catch (e:AutotouchException) {
				assertEquals("http_error", e.type, "error type");
				assertEquals(401, e.status, "status");
				assertEquals("Invalid API key", e.message, "message");
			}
		});

		runTest("upsertLeadByEmail updates scalar fields on existing lead or creates new lead", function() {
			var calls = 0;
			var rec = makeRecorder(function(req) {
				calls++;
				if (req.url == "https://app.autotouch.ai/api/leads/query") {
					if (calls == 1) {
						return {status: 200, body: '{"leads":[{"id":"lead_9","email":"ada@acme.com"}]}'};
					}
					return {status: 200, body: '{"leads":[]}'};
				}
				return {status: 200, body: '{"id":"lead_9","job_title":"VP"}'};
			});
			var client = new Client({apiKey: "stk_1", transport: rec.transport});
			client.upsertLeadByEmail("ada@acme.com", {job_title: "VP", phone: "+14155550100"});
			client.upsertLeadByEmail("grace@acme.com", {first_name: "Grace"});
			assertEquals(4, rec.requests.length, "4 requests total");
			assertEquals("PUT", rec.requests[1].method, "update existing");
			assertEquals("https://app.autotouch.ai/api/leads/lead_9", rec.requests[1].url, "update url");
			assertTrue(!Reflect.hasField(rec.requests[1].body, "phone"), "strips phone from PUT");
			assertEquals("POST", rec.requests[3].method, "create new");
			assertEquals("https://app.autotouch.ai/api/leads/", rec.requests[3].url, "create url");
			assertEquals("grace@acme.com", rec.requests[3].body.email, "create email");
		});

		Sys.println('Completed: $passed passed, $failed failed.');
		if (failed > 0) {
			Sys.exit(1);
		}
	}
}
