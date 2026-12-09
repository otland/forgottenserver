#define BOOST_TEST_MODULE networkmessage

#include "../otpch.h"

#include "../networkmessage.h"

#include <boost/test/unit_test.hpp>

BOOST_AUTO_TEST_CASE(test_remaining_length)
{
	NetworkMessage msg;
	msg.setLength(20);
	BOOST_TEST(msg.getRemainingBufferLength() == 12);

	msg.skipBytes(12);
	BOOST_TEST(msg.getRemainingBufferLength() == 0);

	msg.skipBytes(1);
	BOOST_TEST(msg.getRemainingBufferLength() == 0);
}

BOOST_AUTO_TEST_CASE(test_skip_bytes_stays_inside_the_buffer)
{
	NetworkMessage msg;
	msg.skipBytes(-8);
	BOOST_TEST(msg.getBufferPosition() == 0);
	BOOST_TEST(!msg.isOverrun());

	msg.skipBytes(-1);
	BOOST_TEST(msg.getBufferPosition() == 0);
	BOOST_TEST(msg.isOverrun());

	msg.reset();
	msg.skipBytes(NETWORKMESSAGE_MAXSIZE - NetworkMessage::INITIAL_BUFFER_POSITION);
	BOOST_TEST(msg.getBufferPosition() == NETWORKMESSAGE_MAXSIZE);
	BOOST_TEST(!msg.isOverrun());

	msg.skipBytes(1);
	BOOST_TEST(msg.getBufferPosition() == NETWORKMESSAGE_MAXSIZE);
	BOOST_TEST(msg.isOverrun());
}
