#include "forwarded.h"

namespace tfs::http {

std::optional<boost::asio::ip::address> parseForwardedFor(std::string_view value)
{
	if (auto comma = value.rfind(','); comma != std::string_view::npos) {
		value.remove_prefix(comma + 1);
	}

	constexpr std::string_view whitespace = " \t";
	auto first = value.find_first_not_of(whitespace);
	if (first == std::string_view::npos) {
		return std::nullopt;
	}
	value = value.substr(first, value.find_last_not_of(whitespace) - first + 1);

	boost::system::error_code ec;
	auto address = boost::asio::ip::make_address(value, ec);
	if (ec) {
		return std::nullopt;
	}
	return address;
}

} // namespace tfs::http
