"""HTTPS transport for the fixed GridWalk data sources."""
import http.client
import ipaddress
import socket
import ssl
import subprocess
import time
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, HTTPSHandler, ProxyHandler, Request, build_opener

MAX_BODY = 1_000_000
DNS_CACHE = {}


class OfficialHTTPSConnection(http.client.HTTPSConnection):
    """Use public AliDNS only for the two official junior hosts with broken VPC DNS.

    The original hostname remains in TLS SNI and certificate validation.
    No global resolver/hosts changes and no fixed CDN addresses.
    """
    def connect(self):
        started = time.monotonic()
        addresses = []
        saved = DNS_CACHE.get(self.host)
        if saved and time.monotonic() < saved[1]:
            addresses = saved[0]
        for resolver in (() if addresses else ('223.5.5.5', '223.6.6.6')):
            try:
                result = subprocess.run(['dig', '+noall', '+answer', '+time=4', '+tries=1', '@' + resolver, self.host, 'A'],
                                        capture_output=True, text=True, timeout=5, check=False)
            except subprocess.TimeoutExpired:
                continue
            ttl = 60
            for line in result.stdout.splitlines():
                fields = line.split()
                if len(fields) != 5 or fields[3] != 'A':
                    continue
                try:
                    ip = ipaddress.ip_address(fields[4])
                    if ip.version == 4 and ip.is_global:
                        addresses.append(str(ip))
                        ttl = min(ttl, max(0, int(fields[1])))
                except ValueError:
                    pass
            if addresses:
                DNS_CACHE[self.host] = (addresses, time.monotonic() + ttl)
                break
        if not addresses:
            raise OSError('Official host DNS lookup failed')
        self.timeout = max(1, self.timeout - (time.monotonic() - started))
        self._create_connection = lambda address, timeout, source_address=None: socket.create_connection(
            (addresses[0], address[1]), timeout, source_address)
        super().connect()


class OfficialHTTPSHandler(HTTPSHandler):
    def https_open(self, request):
        connection = OfficialHTTPSConnection if request.host in ('www.fiaformula2.com', 'www.fiaformula3.com') else http.client.HTTPSConnection
        return self.do_open(connection, request, context=ssl.create_default_context())


class SameOriginRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        before, after = urlsplit(request.full_url), urlsplit(newurl)
        if after.scheme != 'https' or after.hostname != before.hostname or after.port not in (None, 443):
            raise ValueError('Unexpected upstream redirect')
        return super().redirect_request(request, fp, code, message, headers, newurl)


def fetch(url, timeout=8):
    request = Request(url, headers={'User-Agent': 'GridWalkCache/0.1.0', 'Accept': 'application/json,text/html', 'Accept-Encoding': 'identity'})
    opener = build_opener(ProxyHandler({}), OfficialHTTPSHandler(), SameOriginRedirect())
    with opener.open(request, timeout=timeout) as response:
        # Redirects must remain on the fixed upstream host.
        if urlsplit(response.url).hostname != urlsplit(url).hostname:
            raise ValueError('Unexpected upstream redirect')
        return response.read(MAX_BODY + 1)
