#include <doctest/doctest.h>
#include <initializer_list>
#include "core/Scale.h"

using namespace dui::core;

TEST_CASE("ScalePx is identity at 100%") {
    CHECK(ScalePx(0, 100) == 0);
    CHECK(ScalePx(1, 100) == 1);
    CHECK(ScalePx(14, 100) == 14);
    CHECK(ScalePx(760, 100) == 760);
}

TEST_CASE("ScalePx rounds to nearest at fractional scales") {
    CHECK(ScalePx(14, 125) == 18);   // 17.5 -> 18
    CHECK(ScalePx(14, 150) == 21);
    CHECK(ScalePx(14, 175) == 25);   // 24.5 -> 25
    CHECK(ScalePx(14, 200) == 28);
    CHECK(ScalePx(14, 250) == 35);
    CHECK(ScalePx(760, 125) == 950);
    CHECK(ScalePx(760, 175) == 1330);
    CHECK(ScalePx(760, 250) == 1900);
    CHECK(ScalePx(2, 125) == 3);     // 2.5 -> 3
}

TEST_CASE("ScalePx never collapses a non-zero value to zero") {
    for (int s : {100, 125, 150, 175, 200, 250}) {
        CHECK(ScalePx(1, s) >= 1);
        CHECK(ScalePx(-1, s) <= -1);
    }
    CHECK(ScalePx(1, 50) == 1);
}

TEST_CASE("ScalePx handles negative values symmetrically") {
    CHECK(ScalePx(-14, 125) == -18);
    CHECK(ScalePx(-760, 250) == -1900);
}

TEST_CASE("ScaleF is exact") {
    CHECK(ScaleF(14.0f, 125) == doctest::Approx(17.5f));
    CHECK(ScaleF(1.0f, 250) == doctest::Approx(2.5f));
}

TEST_CASE("DpiToScale / ScaleToDpi") {
    CHECK(DpiToScale(96) == 100);
    CHECK(DpiToScale(120) == 125);
    CHECK(DpiToScale(144) == 150);
    CHECK(DpiToScale(168) == 175);
    CHECK(DpiToScale(192) == 200);
    CHECK(DpiToScale(240) == 250);
    CHECK(ScaleToDpi(250) == 240);
    CHECK(DpiToScale(0) == 100);
}

TEST_CASE("NearestAssetScale picks the closest provided bitmap scale") {
    CHECK(NearestAssetScale(100) == 100);
    CHECK(NearestAssetScale(110) == 100);
    CHECK(NearestAssetScale(113) == 125);
    CHECK(NearestAssetScale(175) == 175);
    CHECK(NearestAssetScale(225) == 250);
    CHECK(NearestAssetScale(300) == 250);
    CHECK(NearestAssetScale(90) == 100);
}
