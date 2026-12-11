set(http_SRC
	${CMAKE_CURRENT_LIST_DIR}/cacheinfo.cpp
	${CMAKE_CURRENT_LIST_DIR}/error.cpp
	${CMAKE_CURRENT_LIST_DIR}/forwarded.cpp
	${CMAKE_CURRENT_LIST_DIR}/http.cpp
	${CMAKE_CURRENT_LIST_DIR}/listener.cpp
	${CMAKE_CURRENT_LIST_DIR}/login.cpp
	${CMAKE_CURRENT_LIST_DIR}/router.cpp
	${CMAKE_CURRENT_LIST_DIR}/session.cpp
	)

set(http_HDR
	${CMAKE_CURRENT_LIST_DIR}/cacheinfo.h
	${CMAKE_CURRENT_LIST_DIR}/error.h
	${CMAKE_CURRENT_LIST_DIR}/forwarded.h
	${CMAKE_CURRENT_LIST_DIR}/http.h
	${CMAKE_CURRENT_LIST_DIR}/listener.h
	${CMAKE_CURRENT_LIST_DIR}/login.h
	${CMAKE_CURRENT_LIST_DIR}/router.h
	${CMAKE_CURRENT_LIST_DIR}/session.h
	)

add_library(http OBJECT ${http_SRC})
# tfslib defines this in definitions.h; it changes the ABI of inline Boost.Asio functions (BOOST_ASIO_SYNC_OP_VOID),
# so every translation unit linked into tfs must agree on it
target_compile_definitions(http PRIVATE BOOST_ASIO_NO_DEPRECATED)
target_link_libraries(http PRIVATE Boost::json)
set_target_properties(http PROPERTIES UNITY_BUILD ${ENABLE_UNITY_BUILD})

if (BUILD_TESTING)
    add_subdirectory(tests)
endif()
