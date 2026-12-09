"""Login, character list, logout: typed and clicked like a player would."""


def test_login_by_typing(clients, character):
    someone = character()
    client = clients(1)[0]
    client.open_login()
    client.lua("T.find('clientComboBox'):setCurrentOption(1310) T.find('httpLoginBox'):setChecked(true)")
    client.fill("serverHostTextEdit", "http://127.0.0.1/")
    client.fill("serverPortTextEdit", "8080")
    client.fill("accountNameTextEdit", someone.email)
    client.fill("accountPasswordTextEdit", someone.password)
    client.screen.key("Return")
    client.wait("return T.find('charactersWindow')", 60)
    client.screen.key("Return")
    client.wait("return g_game.isOnline()", 30)
    assert client.state["name"] == someone.name
    assert client.state["position"] == someone.state["position"]
