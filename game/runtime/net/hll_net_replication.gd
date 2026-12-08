class_name HllNetReplication
extends RefCounted
## The replication half of HllNet: the domains this peer declared, and the host-side or
## client-side replica that carries them. Every peer must declare the same domains: the
## client refuses a domain it did not declare, and the host only publishes a domain that
## has a provider.

var host: HllReplicaHost = null
var client: HllReplicaClient = null
## domain -> {"validator": Callable, "provider": Callable}
var _declared: Dictionary = {}


## Declares a domain (a dictionary with text keys). `validator` is
## `func(data: Dictionary) -> String` and runs on clients ("" accepts); `provider` is
## `func() -> Dictionary` and runs on the host. Returns "" or why it was refused.
func declare(domain: StringName, validator: Callable, provider: Callable = Callable()) -> String:
	_declared[domain] = {"validator": validator, "provider": provider}
	if host != null and provider.is_valid() and not host.has_domain(domain):
		var problem := host.add_domain(domain, provider)
		if not problem.is_empty():
			return problem
	if client != null:
		client.declare(domain, validator)
	return ""


func start_host(epoch: int, send: Callable, now_msec: Callable) -> void:
	client = null
	host = HllReplicaHost.new(epoch, send, now_msec)
	for domain: StringName in _declared:
		var provider: Callable = _declared[domain]["provider"]
		if provider.is_valid():
			host.add_domain(domain, provider)


func start_client(send_to_host: Callable, now_msec: Callable) -> void:
	host = null
	client = HllReplicaClient.new(send_to_host, now_msec)
	for domain: StringName in _declared:
		client.declare(domain, _declared[domain]["validator"])


func stop_host() -> void:
	host = null


## Host: publish every domain that changed, now.
func flush() -> void:
	if host != null:
		host.refresh()


## What this peer holds of a domain: the last published copy on the host, the mirror on
## a client. It is a copy; change nothing through it.
func data(domain: StringName) -> Dictionary:
	if host != null:
		return host.data_of(domain)
	return client.data(domain).duplicate(true) if client != null else {}


func rev(domain: StringName) -> int:
	if host != null:
		return host.rev(domain)
	return client.rev(domain) if client != null else 0
