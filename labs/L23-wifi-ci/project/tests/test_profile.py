"""Fast tests: the generated text only. No radio, no root, milliseconds."""
import pytest
import wifi_profile

WPA3 = {"ssid": "ci", "security": "wpa3", "secret": "correct-horse-battery"}


@pytest.mark.parametrize("make", [wifi_profile.station, wifi_profile.access_point])
def test_wpa3_never_offers_a_psk(make):
    assert "WPA-PSK" not in make(WPA3)


def test_unknown_security_is_an_error():
    with pytest.raises(KeyError):
        wifi_profile.station({**WPA3, "security": "wep"})
