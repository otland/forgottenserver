set(tests_SRC
    ${CMAKE_CURRENT_LIST_DIR}/test_cacheinfo.cpp
    ${CMAKE_CURRENT_LIST_DIR}/test_forwarded.cpp
    ${CMAKE_CURRENT_LIST_DIR}/test_login.cpp
    )

foreach(test_src ${tests_SRC})
    get_filename_component(test_name ${test_src} NAME_WE)
    add_executable(${test_name} ${test_src})
    target_link_libraries(${test_name} PRIVATE http tfslib Boost::unit_test_framework)

    add_test(NAME ${test_name} COMMAND ${test_name})
endforeach()
