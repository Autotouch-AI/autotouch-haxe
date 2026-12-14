package autotouch;

typedef HttpRequest = {
	var method:String;
	var url:String;
	var headers:Map<String, String>;
	var body:Null<String>;
}

typedef HttpResponse = {
	var status:Int;
	var body:String;
	@:optional var headers:Map<String, String>;
}

typedef Transport = HttpRequest->HttpResponse;

typedef ClientOptions = {
	@:optional var apiKey:String;
	@:optional var baseUrl:String;
	@:optional var userAgent:String;
	@:optional var transport:Transport;
}

typedef DeleteSelection = {
	var mode:String;
	var ids:Array<String>;
}

typedef DeletePayload = {
	var selection:DeleteSelection;
}

class AutotouchException extends haxe.Exception {
	public var type(default, null):String;
	public var status(default, null):Null<Int>;
	public var body(default, null):Dynamic;
	public var rawBody(default, null):Null<String>;

	public function new(type:String, message:String, ?status:Null<Int>, ?body:Dynamic, ?rawBody:Null<String>) {
		super(message);
		this.type = type;
		this.status = status;
		this.body = body;
		this.rawBody = rawBody;
	}

	override public function toString():String {
		if (status != null) {
			return 'AutotouchException[$type $status]: $message';
		}
		return 'AutotouchException[$type]: $message';
	}
}
