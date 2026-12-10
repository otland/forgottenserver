#define BOOST_TEST_MODULE http_forwarded

#include "../../otpch.h"

#include "../forwarded.h"

#include <boost/test/unit_test.hpp>

using boost::asio::ip::make_address;
using tfs::http::parseForwardedFor;

BOOST_AUTO_TEST_CASE(test_single_ipv4)
{
	auto address = parseForwardedFor("74.125.224.72");
	BOOST_TEST_REQUIRE(address.has_value());
	BOOST_TEST(*address == make_address("74.125.224.72"));
}

BOOST_AUTO_TEST_CASE(test_single_ipv6)
{
	auto address = parseForwardedFor("2001:db8::1");
	BOOST_TEST_REQUIRE(address.has_value());
	BOOST_TEST(*address == make_address("2001:db8::1"));
}

BOOST_AUTO_TEST_CASE(test_rightmost_entry_wins)
{
	// entries before the last one were sent by the client and can be forged
	auto address = parseForwardedFor("1.2.3.4, 10.0.0.1,74.125.224.72");
	BOOST_TEST_REQUIRE(address.has_value());
	BOOST_TEST(*address == make_address("74.125.224.72"));
}

BOOST_AUTO_TEST_CASE(test_whitespace_is_trimmed)
{
	auto address = parseForwardedFor(" \t74.125.224.72 \t");
	BOOST_TEST_REQUIRE(address.has_value());
	BOOST_TEST(*address == make_address("74.125.224.72"));
}

BOOST_AUTO_TEST_CASE(test_invalid_rightmost_entry)
{
	// a valid address before it doesn't count, the proxy vouches only for the last one
	BOOST_TEST(!parseForwardedFor("74.125.224.72, unknown").has_value());
	BOOST_TEST(!parseForwardedFor("74.125.224.72:7171").has_value());
	BOOST_TEST(!parseForwardedFor("[2001:db8::1]").has_value());
}

BOOST_AUTO_TEST_CASE(test_empty)
{
	BOOST_TEST(!parseForwardedFor("").has_value());
	BOOST_TEST(!parseForwardedFor("  ").has_value());
	BOOST_TEST(!parseForwardedFor("74.125.224.72,").has_value());
}
