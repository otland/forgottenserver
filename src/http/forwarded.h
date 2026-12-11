#pragma once

#include <boost/asio/ip/address.hpp>
#include <optional>
#include <string_view>

namespace tfs::http {

// Returns the client address a reverse proxy recorded in an X-Forwarded-For header value: the rightmost entry, the
// only one that proxy vouches for (any entries before it were sent by the client). nullopt if that entry is not an IP
// address.
std::optional<boost::asio::ip::address> parseForwardedFor(std::string_view value);

} // namespace tfs::http
