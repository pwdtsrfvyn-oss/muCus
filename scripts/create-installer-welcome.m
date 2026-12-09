#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "Usage: create-installer-welcome source.png destination.rtfd [--verify]\n");
            return 1;
        }
        NSString *source = [NSString stringWithUTF8String:argv[1]];
        NSString *destination = [NSString stringWithUTF8String:argv[2]];
        BOOL verify = argc > 3 && strcmp(argv[3], "--verify") == 0;
        NSString *preview = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".png"]];
        @try {
            NSError *error = nil;
            NSTask *resize = [NSTask new];
            resize.executableURL = [NSURL fileURLWithPath:@"/usr/bin/sips"];
            resize.arguments = @[@"-z", @"192", @"192", @"-s", @"dpiWidth", @"144", @"-s", @"dpiHeight", @"144", source, @"--out", preview];
            resize.standardOutput = [NSFileHandle fileHandleWithNullDevice];
            if (![resize launchAndReturnError:&error]) { NSLog(@"%@", error); return 1; }
            [resize waitUntilExit];
            if (resize.terminationStatus != 0) return 1;
            NSData *displayPNG = [NSData dataWithContentsOfFile:preview options:0 error:&error];
            if (!displayPNG) { NSLog(@"%@", error); return 1; }
            if (!verify) {
                NSFileWrapper *imageFile = [[NSFileWrapper alloc] initRegularFileWithContents:displayPNG];
                imageFile.preferredFilename = @"muCus-preview.png";
                NSTextAttachment *attachment = [[NSTextAttachment alloc] initWithFileWrapper:imageFile];
                NSImage *image = [[NSImage alloc] initWithData:displayPNG];
                if (!image) return 1;
                image.size = NSMakeSize(96, 96);
                attachment.attachmentCell = [[NSTextAttachmentCell alloc] initImageCell:image];
                NSMutableAttributedString *document = [[NSMutableAttributedString alloc] initWithString:@"Welcome to muCus\n\n" attributes:@{NSFontAttributeName: [NSFont boldSystemFontOfSize:26]}];
                NSUInteger iconParagraphStart = document.length;
                [document appendAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]];
                NSString *body = @"\n\nDownload an official macOS installer from Apple and create a bootable USB drive.\n\nThis package installs muCus in Applications. No drive is erased during installation.";
                [document appendAttributedString:[[NSAttributedString alloc] initWithString:body attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:14]}]];
                NSMutableParagraphStyle *iconParagraph = [NSMutableParagraphStyle new];
                iconParagraph.alignment = NSTextAlignmentCenter;
                [document addAttribute:NSParagraphStyleAttributeName value:iconParagraph
                                 range:NSMakeRange(iconParagraphStart, 2)];
                NSData *encoded = [document RTFDFromRange:NSMakeRange(0, document.length) documentAttributes:@{}];
                if (!encoded || ![encoded writeToFile:destination options:NSDataWritingAtomic error:&error]) { NSLog(@"%@", error); return 1; }
            }
            NSData *encoded = [NSData dataWithContentsOfFile:destination options:0 error:&error];
            NSAttributedString *decoded = encoded ? [[NSAttributedString alloc] initWithRTFD:encoded documentAttributes:NULL] : nil;
            if (!decoded) { NSLog(@"Cannot decode installer welcome: %@", error); return 1; }
            __block NSUInteger images = 0;
            __block BOOL valid = YES;
            [decoded enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0, decoded.length) options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
                if (![value isKindOfClass:NSTextAttachment.class]) return;
                NSTextAttachment *attachment = value;
                id<NSTextAttachmentCell> cell = attachment.attachmentCell;
                NSSize size = cell ? cell.cellSize : NSZeroSize;
                valid &= [attachment.fileWrapper.regularFileContents isEqualToData:displayPNG] && size.width > 0 && size.height > 0 && size.width <= 100 && size.height <= 100;
                NSParagraphStyle *paragraph = [decoded attribute:NSParagraphStyleAttributeName
                                                           atIndex:range.location effectiveRange:NULL];
                valid &= paragraph.alignment == NSTextAlignmentCenter;
                images++;
            }];
            if (!valid || images != 1) { NSLog(@"Installer icon bytes, display size, or alignment failed validation"); return 1; }
            puts("Native welcome verified: embedded display PNG decoded at the correct size and centered.");
        } @finally {
            [NSFileManager.defaultManager removeItemAtPath:preview error:NULL];
        }
    }
    return 0;
}
