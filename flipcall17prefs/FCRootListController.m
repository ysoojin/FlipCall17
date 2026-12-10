#import <Preferences/PSListController.h>
@interface FCRootListController : PSListController
@end
@implementation FCRootListController
- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}
@end
