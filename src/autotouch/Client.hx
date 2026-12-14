package autotouch;

import autotouch.Types;
import haxe.Json;
#if sys
import haxe.io.BytesOutput;
import sys.Http;
#else
import haxe.Http;
#end

class Client {
	public static inline var VERSION:String = "0.1.0";
	public static inline var DEFAULT_BASE_URL:String = "https://app.autotouch.ai/api";

	static final CONTACT_CHANNEL_FIELDS:Array<String> = [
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

	public var apiKey(default, null):String;
	public var baseUrl(default, null):String;
	public var userAgent(default, null):String;

	var transport:Transport;

	public function new(?options:ClientOptions) {
		var rawKey:Null<String> = options != null ? options.apiKey : null;
		#if sys
		if (rawKey == null) {
			rawKey = Sys.getEnv("AUTOTOUCH_API_KEY");
		}
		#end
		if (rawKey == null || StringTools.trim(rawKey) == "") {
			throw new AutotouchException("validation_error", "apiKey is required (pass options.apiKey or set AUTOTOUCH_API_KEY).");
		}
		this.apiKey = StringTools.trim(rawKey);

		var rawBase:String = (options != null && options.baseUrl != null) ? options.baseUrl : DEFAULT_BASE_URL;
		var cleanedBase = StringTools.trim(rawBase);
		if (cleanedBase == "") {
			throw new AutotouchException("validation_error", "baseUrl must be a non-empty string.");
		}
		while (StringTools.endsWith(cleanedBase, "/")) {
			cleanedBase = cleanedBase.substr(0, cleanedBase.length - 1);
		}
		this.baseUrl = cleanedBase;

		this.userAgent = (options != null && options.userAgent != null && StringTools.trim(options.userAgent) != "")
			? StringTools.trim(options.userAgent)
			: 'autotouch-haxe/$VERSION';

		this.transport = (options != null && options.transport != null) ? options.transport : defaultTransport;
	}

	// =========================================================================
	// Auth
	// =========================================================================

	public function checkAuth():Dynamic {
		return request("GET", "/auth/check");
	}

	// =========================================================================
	// Leads
	// =========================================================================

	public function createLead(attrs:Dynamic):Dynamic {
		var body = copyObject(attrs, "attrs");
		return request("POST", "/leads/", null, body);
	}

	public function getLead(leadId:String):Dynamic {
		var id = normalizeId(leadId, "leadId");
		return request("GET", '/leads/${StringTools.urlEncode(id)}');
	}

	public function updateLead(leadId:String, attrs:Dynamic):Dynamic {
		var id = normalizeId(leadId, "leadId");
		var body = copyObject(attrs, "attrs");
		rejectContactChannelFields(body);
		return request("PUT", '/leads/${StringTools.urlEncode(id)}', null, body);
	}

	public function addLeadContactChannels(leadId:String, channels:Dynamic):Dynamic {
		var id = normalizeId(leadId, "leadId");
		var body = copyObject(channels, "channels");
		validateContactChannels(body);
		return request("POST", '/leads/${StringTools.urlEncode(id)}/contact-channels', null, body);
	}

	public function queryLeads(?params:Dynamic):Dynamic {
		var body:Dynamic = params != null ? copyObject(params, "params") : {};
		var pagination:Dynamic = {};
		if (Reflect.hasField(body, "pagination") && Reflect.field(body, "pagination") != null) {
			pagination = copyObject(Reflect.field(body, "pagination"), "pagination");
		}
		if (Reflect.hasField(body, "limit")) {
			Reflect.setField(pagination, "limit", Reflect.field(body, "limit"));
			Reflect.deleteField(body, "limit");
		}
		if (Reflect.hasField(body, "cursor")) {
			Reflect.setField(pagination, "cursor", Reflect.field(body, "cursor"));
			Reflect.deleteField(body, "cursor");
		}
		if (!Reflect.hasField(pagination, "limit") || Reflect.field(pagination, "limit") == null) {
			Reflect.setField(pagination, "limit", 25);
		}
		validatePositiveInt(Reflect.field(pagination, "limit"), "limit");
		Reflect.setField(body, "pagination", pagination);
		return request("POST", "/leads/query", null, body);
	}

	public function deleteLeads(leadIds:Array<String>):Dynamic {
		var ids = normalizeIds(leadIds, "leadIds");
		var payload:DeletePayload = {
			selection: {
				mode: "ids",
				ids: ids
			}
		};
		return request("POST", "/leads/delete", null, payload);
	}

	public function upsertLeadByEmail(email:String, ?attrs:Dynamic):Dynamic {
		var normalizedEmail = normalizeId(email, "email");
		var input:Dynamic = attrs != null ? copyObject(attrs, "attrs") : {};
		var page = queryLeads({search: normalizedEmail, limit: 25});
		var targetLower = normalizedEmail.toLowerCase();
		var existing = findMatchingLead(page != null ? Reflect.field(page, "leads") : null, targetLower);

		if (existing != null) {
			var rawId:Dynamic = Reflect.hasField(existing, "id") ? Reflect.field(existing, "id") : Reflect.field(existing, "_id");
			var existingId = normalizeId(Std.isOfType(rawId, String) ? cast(rawId, String) : "", "lead.id");
			var scalarUpdates:Dynamic = {};
			var hasUpdates = false;
			for (k in Reflect.fields(input)) {
				if (!isContactChannelField(k) && k != "custom_fields") {
					Reflect.setField(scalarUpdates, k, Reflect.field(input, k));
					hasUpdates = true;
				}
			}
			if (hasUpdates) {
				return updateLead(existingId, scalarUpdates);
			}
			return existing;
		}

		Reflect.setField(input, "email", normalizedEmail);
		return createLead(input);
	}

	// =========================================================================
	// Companies
	// =========================================================================

	public function createCompany(attrs:Dynamic):Dynamic {
		var body = stringifyEmployeeCount(copyObject(attrs, "attrs"));
		return request("POST", "/companies/", null, body);
	}

	public function getCompany(companyId:String, ?queryParams:Dynamic):Dynamic {
		var id = normalizeId(companyId, "companyId");
		return request("GET", '/companies/${StringTools.urlEncode(id)}', queryParams);
	}

	public function updateCompany(companyId:String, attrs:Dynamic):Dynamic {
		var id = normalizeId(companyId, "companyId");
		var body = copyObject(attrs, "attrs");
		if (Reflect.hasField(body, "domain") && Reflect.field(body, "domain") != null) {
			throw new AutotouchException("validation_error", 'Field "domain" cannot be updated via PATCH /companies/{id}.');
		}
		stringifyEmployeeCount(body);
		return request("PATCH", '/companies/${StringTools.urlEncode(id)}', null, body);
	}

	public function queryCompanies(?params:Dynamic):Dynamic {
		var body:Dynamic = params != null ? copyObject(params, "params") : {};
		if (!Reflect.hasField(body, "qualified_only") || Reflect.field(body, "qualified_only") == null) {
			Reflect.setField(body, "qualified_only", false);
		} else {
			Reflect.setField(body, "qualified_only", Reflect.field(body, "qualified_only") == true);
		}
		if (!Reflect.hasField(body, "limit") || Reflect.field(body, "limit") == null) {
			Reflect.setField(body, "limit", 25);
		}
		validatePositiveInt(Reflect.field(body, "limit"), "limit");
		return request("POST", "/companies/query", null, body);
	}

	public function deleteCompanies(companyIds:Array<String>):Dynamic {
		var ids = normalizeIds(companyIds, "companyIds");
		var payload:DeletePayload = {
			selection: {
				mode: "ids",
				ids: ids
			}
		};
		return request("POST", "/companies/delete", null, payload);
	}

	// =========================================================================
	// Core HTTP Request
	// =========================================================================

	public function request(method:String, path:String, ?query:Dynamic, ?body:Dynamic):Dynamic {
		var queryStr = buildQueryString(query);
		var url = baseUrl + path + queryStr;

		var headers = new Map<String, String>();
		headers.set("Authorization", 'Bearer $apiKey');
		headers.set("Accept", "application/json");
		headers.set("User-Agent", userAgent);

		var encodedBody:Null<String> = null;
		if (body != null) {
			try {
				encodedBody = Json.stringify(body);
			} catch (e:haxe.Exception) {
				throw new AutotouchException("encode_error", 'Failed to encode request body as JSON: ${e.message}');
			}
			headers.set("Content-Type", "application/json");
		}

		var response:HttpResponse;
		try {
			response = transport({
				method: method,
				url: url,
				headers: headers,
				body: encodedBody
			});
		} catch (e:AutotouchException) {
			throw e;
		} catch (e:haxe.Exception) {
			throw new AutotouchException("transport_error", e.message);
		}

		var rawBody = response.body != null ? response.body : "";
		var trimmed = StringTools.trim(rawBody);
		var parsed:Dynamic = null;
		var decodeErr:Null<String> = null;
		if (trimmed != "") {
			try {
				parsed = Json.parse(rawBody);
			} catch (e:haxe.Exception) {
				decodeErr = e.message;
			}
		}

		if (response.status < 200 || response.status >= 300) {
			var errMsg = extractErrorMessage(parsed, rawBody, response.status);
			throw new AutotouchException("http_error", errMsg, response.status, parsed != null ? parsed : rawBody, rawBody);
		}

		if (response.status == 204 || trimmed == "") {
			return {};
		}

		if (decodeErr != null) {
			throw new AutotouchException("decode_error", 'Failed to decode JSON response: $decodeErr', response.status, rawBody, rawBody);
		}

		return parsed;
	}

	// =========================================================================
	// Default Transport
	// =========================================================================

	static function defaultTransport(req:HttpRequest):HttpResponse {
		var http = new Http(req.url);
		for (name => value in req.headers) {
			http.setHeader(name, value);
		}
		if (req.body != null) {
			http.setPostData(req.body);
		}

		var statusCode = 0;
		var responseBody = "";
		var errorMsg:Null<String> = null;

		http.onStatus = function(s:Int) {
			statusCode = s;
		};
		http.onError = function(msg:String) {
			errorMsg = msg;
		};

		#if sys
		var output = new BytesOutput();
		http.customRequest(req.body != null, output, null, req.method);
		responseBody = output.getBytes().toString();
		#else
		http.onData = function(data:String) {
			responseBody = data;
		};
		http.request(req.body != null);
		#end

		if (statusCode == 0 && errorMsg != null) {
			throw new AutotouchException("transport_error", errorMsg);
		}

		return {
			status: statusCode,
			body: responseBody
		};
	}

	// =========================================================================
	// Validation & Helpers
	// =========================================================================

	static function normalizeId(value:Null<String>, fieldName:String):String {
		if (value == null) {
			throw new AutotouchException("validation_error", '$fieldName must be a non-empty string.');
		}
		var cleaned = StringTools.trim(value);
		if (cleaned == "") {
			throw new AutotouchException("validation_error", '$fieldName must be a non-empty string.');
		}
		return cleaned;
	}

	static function normalizeIds(values:Null<Array<String>>, fieldName:String):Array<String> {
		if (values == null || values.length == 0) {
			throw new AutotouchException("validation_error", '$fieldName must contain at least one ID.');
		}
		var out:Array<String> = [];
		for (i in 0...values.length) {
			out.push(normalizeId(values[i], '$fieldName[$i]'));
		}
		return out;
	}

	static function copyObject(value:Dynamic, fieldName:String):Dynamic {
		if (value == null || !Reflect.isObject(value) || Std.isOfType(value, String) || Std.isOfType(value, Array)) {
			throw new AutotouchException("validation_error", '$fieldName must be an object.');
		}
		return Reflect.copy(value);
	}

	static function validatePositiveInt(value:Dynamic, fieldName:String):Void {
		if (!Std.isOfType(value, Int) || cast(value, Int) < 1) {
			throw new AutotouchException("validation_error", '$fieldName must be an integer greater than or equal to 1.');
		}
	}

	static function stringifyEmployeeCount(body:Dynamic):Dynamic {
		if (Reflect.hasField(body, "employee_count")) {
			var ec:Dynamic = Reflect.field(body, "employee_count");
			if (Std.isOfType(ec, Int)) {
				Reflect.setField(body, "employee_count", Std.string(cast(ec, Int)));
			} else if (Std.isOfType(ec, Float)) {
				var f:Float = cast ec;
				if (Math.floor(f) == f) {
					Reflect.setField(body, "employee_count", Std.string(Std.int(f)));
				} else {
					Reflect.setField(body, "employee_count", Std.string(f));
				}
			}
		}
		return body;
	}

	static function isContactChannelField(field:String):Bool {
		return CONTACT_CHANNEL_FIELDS.indexOf(field) != -1;
	}

	static function rejectContactChannelFields(body:Dynamic):Void {
		for (k in Reflect.fields(body)) {
			if (isContactChannelField(k)) {
				throw new AutotouchException(
					"validation_error",
					'Field "$k" cannot be updated via PUT /leads/{id}. Use addLeadContactChannels(leadId, channels) instead.'
				);
			}
		}
	}

	static function validateContactChannels(body:Dynamic):Void {
		var hasEmailsShort = Reflect.hasField(body, "emails") && Reflect.field(body, "emails") != null;
		var hasEmailsLong = (Reflect.hasField(body, "email_addresses") && Reflect.field(body, "email_addresses") != null)
			|| (Reflect.hasField(body, "emailAddresses") && Reflect.field(body, "emailAddresses") != null);
		var hasPhonesShort = Reflect.hasField(body, "phones") && Reflect.field(body, "phones") != null;
		var hasPhonesLong = (Reflect.hasField(body, "phone_numbers") && Reflect.field(body, "phone_numbers") != null)
			|| (Reflect.hasField(body, "phoneNumbers") && Reflect.field(body, "phoneNumbers") != null);

		var hasEmails = hasEmailsShort || hasEmailsLong;
		var hasPhones = hasPhonesShort || hasPhonesLong;

		if (!hasEmails && !hasPhones) {
			throw new AutotouchException("validation_error", "Provide at least one of emails, email_addresses, phones, or phone_numbers.");
		}
		if (hasEmailsShort && hasEmailsLong) {
			throw new AutotouchException("validation_error", "Provide emails or email_addresses, not both.");
		}
		if (hasPhonesShort && hasPhonesLong) {
			throw new AutotouchException("validation_error", "Provide phones or phone_numbers, not both.");
		}
	}

	static function buildQueryString(params:Dynamic):String {
		if (params == null) {
			return "";
		}
		var obj = copyObject(params, "query");
		var keys = Reflect.fields(obj);
		keys.sort(function(a:String, b:String):Int {
			return a < b ? -1 : (a > b ? 1 : 0);
		});
		var parts:Array<String> = [];
		for (k in keys) {
			var v:Dynamic = Reflect.field(obj, k);
			if (v != null) {
				var strVal = Std.isOfType(v, Bool) ? (v == true ? "true" : "false") : Std.string(v);
				parts.push('${StringTools.urlEncode(k)}=${StringTools.urlEncode(strVal)}');
			}
		}
		return parts.length > 0 ? "?" + parts.join("&") : "";
	}

	static function extractErrorMessage(parsed:Dynamic, rawBody:String, status:Int):String {
		if (parsed != null && Reflect.isObject(parsed) && !Std.isOfType(parsed, String)) {
			var detail:Dynamic = Reflect.field(parsed, "detail");
			if (Std.isOfType(detail, String) && StringTools.trim(cast(detail, String)) != "") {
				return cast detail;
			}
			if (Std.isOfType(detail, Array)) {
				var arr:Array<Dynamic> = cast detail;
				if (arr.length > 0 && Reflect.isObject(arr[0])) {
					var msg:Dynamic = Reflect.field(arr[0], "msg");
					if (Std.isOfType(msg, String) && StringTools.trim(cast(msg, String)) != "") {
						return cast msg;
					}
				}
			}
			var message:Dynamic = Reflect.field(parsed, "message");
			if (Std.isOfType(message, String) && StringTools.trim(cast(message, String)) != "") {
				return cast message;
			}
			var err:Dynamic = Reflect.field(parsed, "error");
			if (Std.isOfType(err, String) && StringTools.trim(cast(err, String)) != "") {
				return cast err;
			}
			if (err != null && Reflect.isObject(err)) {
				var errMessage:Dynamic = Reflect.field(err, "message");
				if (Std.isOfType(errMessage, String) && StringTools.trim(cast(errMessage, String)) != "") {
					return cast errMessage;
				}
			}
		}
		var trimmed = StringTools.trim(rawBody);
		return trimmed != "" ? trimmed : 'HTTP $status';
	}

	static function findMatchingLead(leads:Dynamic, targetLower:String):Dynamic {
		if (leads == null || !Std.isOfType(leads, Array)) {
			return null;
		}
		var arr:Array<Dynamic> = cast leads;
		for (lead in arr) {
			if (lead != null && emailMatchesLead(lead, targetLower)) {
				return lead;
			}
		}
		return null;
	}

	static function emailMatchesLead(lead:Dynamic, targetLower:String):Bool {
		if (!Reflect.isObject(lead)) {
			return false;
		}
		var email:Dynamic = Reflect.field(lead, "email");
		if (Std.isOfType(email, String) && StringTools.trim(cast(email, String)).toLowerCase() == targetLower) {
			return true;
		}
		var addrs:Dynamic = Reflect.field(lead, "email_addresses");
		if (Std.isOfType(addrs, Array)) {
			var list:Array<Dynamic> = cast addrs;
			for (entry in list) {
				if (Std.isOfType(entry, String)) {
					if (StringTools.trim(cast(entry, String)).toLowerCase() == targetLower) {
						return true;
					}
				} else if (entry != null && Reflect.isObject(entry)) {
					var addr:Dynamic = Reflect.field(entry, "address");
					if (addr == null) addr = Reflect.field(entry, "email");
					if (addr == null) addr = Reflect.field(entry, "value");
					if (Std.isOfType(addr, String) && StringTools.trim(cast(addr, String)).toLowerCase() == targetLower) {
						return true;
					}
				}
			}
		}
		return false;
	}
}
