# frozen_string_literal: true

require "ipaddr"
require "uri"

# Guards administrator- and user-supplied AI/agent endpoint URLs against SSRF to
# cloud metadata services, link-local/multicast/unspecified ranges, and (when
# running in multi-tenant managed SaaS mode) loopback or private networks.
module Ai::EndpointUrlValidator
  ALWAYS_BLOCKED_NETWORKS = %w[
    0.0.0.0/8 224.0.0.0/4 240.0.0.0/4 ::/128 ff00::/8
    fd00:ec2::254/128 100.100.100.200/32
  ].map { |range| IPAddr.new(range) }.freeze

  METADATA_HOSTS = %w[
    metadata
    metadata.google.internal
    metadata.goog
    instance-data
  ].freeze

  MANAGED_INTERNAL_SUFFIXES = %w[
    .localhost
    .local
    .internal
  ].freeze

  module_function

  def allowed?(raw_url, managed: Rails.application.config.app_mode.managed?, resolve: false)
    reason(raw_url, managed:, resolve:).nil?
  end

  def reason(raw_url, managed: Rails.application.config.app_mode.managed?, resolve: false)
    uri = URI.parse(raw_url.to_s.strip)
    return :invalid_scheme unless uri.is_a?(URI::HTTP) && uri.host.present?
    return :https_required if managed && uri.scheme != "https"

    host = uri.hostname.to_s.downcase.chomp(".")
    return :disallowed_address if METADATA_HOSTS.include?(host)
    if managed && (host == "localhost" || MANAGED_INTERNAL_SUFFIXES.any? { |suffix| host.end_with?(suffix) })
      return :disallowed_address
    end

    addresses = ip_literal_addresses(host)
    if addresses.empty? && resolve
      addresses = resolve_addresses(host)
    end

    return :disallowed_address if addresses.any? { |address| disallowed_ip?(address, managed:) }

    nil
  rescue URI::InvalidURIError
    :invalid_url
  end

  def disallowed_ip?(address, managed:)
    ip = NetworkAddress.embedded_ipv4(IPAddr.new(address.to_s))
    return true if ip.link_local? || ALWAYS_BLOCKED_NETWORKS.any? { |net| net.include?(ip) }
    return false unless managed

    !NetworkAddress.public?(ip.to_s)
  rescue IPAddr::Error
    true
  end

  def ip_literal_addresses(host)
    IPAddr.new(host)
    [ host ]
  rescue IPAddr::InvalidAddressError
    []
  end

  def resolve_addresses(host)
    Addrinfo.getaddrinfo(host, nil, nil, :STREAM).map(&:ip_address).uniq
  rescue SocketError
    []
  end
end
