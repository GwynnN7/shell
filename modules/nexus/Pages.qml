import QtQuick
import Caelestia.Config
import qs.components
import qs.modules.nexus

Item {
    id: root

    required property NexusState nState

    property int lastPageIdx
    property int animOff
    property Item currentItem
    // NOTE(fork): counts the loads, so a page that is still being made when the next one is asked
    // for is thrown away once it is done. It used to be left behind under the one after it, which
    // happened when the settings were opened straight on a page
    property int loadCount

    function loadPage(idx: int): void {
        if (currentItem)
            currentItem.destroy();
        currentItem = null;
        const load = ++loadCount;

        const comp = PageCompRegistry.compFor(idx);
        const incubator = comp.incubateObject(container, {
            nState
        });

        const attach = () => {
            if (load !== root.loadCount) {
                incubator.object.destroy();
                return;
            }
            incubator.object.anchors.fill = container;
            currentItem = incubator.object;
        };

        if (incubator.status === Component.Ready)
            attach();
        else
            incubator.onStatusChanged = status => {
                if (status === Component.Ready)
                    attach();
            };
    }

    Item {
        id: container

        objectName: "PageContainer"
        anchors.fill: parent
        layer.enabled: opacity < 1
        Component.onCompleted: root.loadPage(root.nState.currentPageIdx)
    }

    Connections {
        function onCurrentPageIdxChanged(): void {
            switchAnim.complete();
            root.animOff = root.Tokens.padding.extraLarge * (root.nState.currentPageIdx > root.lastPageIdx ? 1 : -1);
            switchAnim.start();
            root.lastPageIdx = root.nState.currentPageIdx;
        }

        // A search result landing on another sub-page of the page already open: the
        // page index never changes, so rebuild it to replay the new sub-page stack.
        // Straight across rather than up or down, since it is not a move through the
        // sidebar.
        function onReloadPage(): void {
            switchAnim.complete();
            root.animOff = 0;
            switchAnim.start();
        }

        target: root.nState
    }

    SequentialAnimation {
        id: switchAnim

        Anim {
            target: container
            property: "opacity"
            to: 0
            type: Anim.DefaultEffects
        }
        ScriptAction {
            script: root.loadPage(root.nState.currentPageIdx)
        }
        PropertyAction {
            target: container.anchors
            property: "topMargin"
            value: root.animOff
        }
        PropertyAction {
            target: container.anchors
            property: "bottomMargin"
            value: -root.animOff
        }
        ParallelAnimation {
            Anim {
                target: container
                property: "opacity"
                from: 0
                to: 1
                type: Anim.SlowEffects
            }
            Anim {
                target: container.anchors
                properties: "topMargin,bottomMargin"
                to: 0
                type: Anim.SlowEffects
            }
        }
    }
}
