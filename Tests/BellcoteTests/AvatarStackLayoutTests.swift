import Testing
@testable import Bellcote

struct AvatarStackLayoutTests {
    @Test func indexFollowsVisibleSlivers() {
        // size 18 → step 9; 3 avatars → width 36
        #expect(AvatarStackLayout.index(forX: 0, count: 3, size: 18) == 0)
        #expect(AvatarStackLayout.index(forX: 8.9, count: 3, size: 18) == 0)
        #expect(AvatarStackLayout.index(forX: 9, count: 3, size: 18) == 1)
        #expect(AvatarStackLayout.index(forX: 20, count: 3, size: 18) == 2)
        #expect(AvatarStackLayout.index(forX: 35.9, count: 3, size: 18) == 2)
        #expect(AvatarStackLayout.index(forX: 36, count: 3, size: 18) == nil)
        #expect(AvatarStackLayout.index(forX: -1, count: 3, size: 18) == nil)
    }

    @Test func focusedAvatarDrawnLast() {
        #expect(AvatarStackLayout.drawOrder(count: 4, focus: nil) == [0, 1, 2, 3])
        #expect(AvatarStackLayout.drawOrder(count: 4, focus: 1) == [0, 2, 3, 1])
        #expect(AvatarStackLayout.drawOrder(count: 4, focus: 9) == [0, 1, 2, 3])
    }

    @Test func scrollMovesFocusWithinBounds() {
        #expect(AvatarStackLayout.moved(focus: nil, by: -1, count: 3) == 1)
        #expect(AvatarStackLayout.moved(focus: 0, by: -1, count: 3) == 0)
        #expect(AvatarStackLayout.moved(focus: 2, by: 1, count: 3) == 2)
    }

    @Test func stepIsHalfTheSizeAndWidthGrowsByStep() {
        #expect(AvatarStackLayout.step(size: 18) == 9)
        #expect(AvatarStackLayout.width(count: 1, size: 18) == 18)
        // 5 avatars, 50% overlap: 18 + 4 × 9 = 54 pt
        #expect(AvatarStackLayout.width(count: MenuBarPresentation.maxAvatars, size: 18) == 54)
        #expect(AvatarStackLayout.width(count: 0, size: 18) == 18)
    }

    @Test func emptyStackHasNoHitsOrOrder() {
        #expect(AvatarStackLayout.index(forX: 5, count: 0, size: 18) == nil)
        #expect(AvatarStackLayout.drawOrder(count: 0, focus: nil).isEmpty)
        #expect(AvatarStackLayout.moved(focus: nil, by: 1, count: 0) == 0)
    }

    @Test func scrollFromNaturalOrderStartsAtTopAvatar() {
        #expect(AvatarStackLayout.moved(focus: nil, by: 1, count: 3) == 2)
        #expect(AvatarStackLayout.moved(focus: nil, by: -5, count: 3) == 0)
        #expect(AvatarStackLayout.moved(focus: 0, by: 2, count: 3) == 2)
    }
}
